import Combine
import SwiftUI

extension Notification.Name {
    static let contentModelDidUpdate = Notification.Name(
        "PlaybackModelDidUpdate"
    )
    static let trackDetailsDidLoad = Notification.Name("SpotifyTrackDetailsDidLoad")
}

enum PlayerType {
    case spotify
    case appleMusic

    var bundleIdentifier: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .appleMusic: return "com.apple.Music"
        }
    }
}

enum LongFormTitleStyle: String, CaseIterable, Identifiable {
    case titleOnly
    case segmentOnly
    case titleAndSegment

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .titleOnly: return "Title Only"
        case .segmentOnly: return "Chapter/Episode Only"
        case .titleAndSegment: return "Title + Chapter/Episode"
        }
    }
}

enum PreferredPlayer: String, CaseIterable, Identifiable {
    case automatic
    case spotify
    case appleMusic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        }
    }
}

enum LongFormKind {
    case audiobook
    case podcastEpisode
}

struct LongFormInfo {
    let kind: LongFormKind
    let title: String      // book or show title
    let authors: [String]  // authors or publisher
    let segmentTitle: String? // chapter or episode title
}

struct PlaybackInfo {
    let artist: String
    let title: String
    let isPlaying: Bool
    let imageURL: URL?
    let totalTime: Double
    let currentTime: Double
    let image: Image?
    let isLiked: Bool?
    let longFormInfo: LongFormInfo?
    /// Player volume in 0...100, nil if it could not be read.
    let volume: Int?
}

protocol MusicPlayerController {
    func fetchNowPlayingInfo() -> PlaybackInfo?
    func togglePlayPause()
    func skipForward()
    func skipBack()
    func updatePlaybackPosition(to seconds: Double)
    func openApp()
    func toggleLiked(completion: @escaping () -> Void)
    func likeTrack(completion: @escaping () -> Void)
    func unlikeTrack(completion: @escaping () -> Void)
    func setVolume(_ volume: Int)
}

class PlaybackModel: ObservableObject {
    @Published var imageURL: URL?
    @Published var image: Image? = nil
    @Published var isPlaying: Bool = false
    @Published var title: String = ""
    @Published var artist: String = ""
    @Published var totalTime: Double = 1
    @Published var currentTime: Double = 0 {
        didSet { currentTimeDate = Date() }
    }
    private(set) var currentTimeDate = Date()
    @Published var playerType: PlayerType
    @Published var isLiked: Bool? = nil
    /// True until the player has confirmed a change of `isLiked`.
    @Published private(set) var isLikePending = false
    @Published var longFormInfo: LongFormInfo? = nil
    /// Player volume in 0...100, nil when unavailable.
    @Published var volume: Double? = nil

    private var expectedIsPlaying: Bool?

    private let preferences: MusicPlayerPreferencesModel
    var controller: MusicPlayerController
    private var timer: Timer?

    private var cancellable: AnyCancellable?

    // While the user adjusts volume, polled values (and polling itself, which
    // blocks the main thread) are skipped so the slider doesn't jump or stutter.
    private var ignorePolledVolumeUntil = Date.distantPast
    private var lastSentVolume: Int?
    private var volumeBeforeMute: Double = 50

    var playerIconName: String {
        return playerType == .appleMusic ? "AppleMusicIcon" : "SpotifyIcon"
    }

    var isLikingImplemented: Bool {
        return playerType == .spotify
    }

    init(preferences: MusicPlayerPreferencesModel) {
        self.preferences = preferences

        let (controller, type) = Self.selectController(
            for: preferences.preferredMusicApp,
            preferences: preferences
        )
        self.controller = controller
        self.playerType = type

        fetchInfo()
        startPolling()

        // Both players announce play, pause and track changes whatever caused
        // them (media keys, headphones, their own window), so don't wait for
        // the timer.
        for name in [
            "com.spotify.client.PlaybackStateChanged",
            "com.apple.Music.playerInfo",
        ] {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.followRunningPlayer()
                self?.fetchInfo()
                // They may still report the old state right after
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.fetchInfo() }
            }
        }

        // They don't always say goodbye
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            let app =
                notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication
            guard ["com.spotify.client", "com.apple.Music"].contains(app?.bundleIdentifier)
            else { return }
            self?.followRunningPlayer()
            self?.fetchInfo()
        }

        // The Live Activity may have expired
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.fetchInfo()
        }

        NotificationCenter.default.addObserver(
            forName: .trackDetailsDidLoad, object: nil, queue: .main
        ) { [weak self] _ in
            self?.fetchInfo()
        }

        cancellable = preferences.$preferredMusicApp
            .removeDuplicates()
            .sink { [weak self] newPreference in
                self?.switchPlayer(to: newPreference)
            }
    }

    /// An example song, for pictures of the popover. It never asks a player.
    init(example image: Image, preferences: MusicPlayerPreferencesModel) {
        self.preferences = preferences
        controller = SpotifyController(preferences: preferences)
        playerType = .spotify
        self.image = image
        title = "Golden Hour"
        artist = "The Evening Lights"
        isPlaying = true
        totalTime = 214
        currentTime = 83
        isLiked = true
        volume = 70
    }

    /// While the popover is open, which shows the position and the volume. Players don't
    /// announce those.
    var isWatched = false {
        didSet {
            guard isWatched != oldValue else { return }
            startPolling()
            // Not before the popover is on screen
            if isWatched { DispatchQueue.main.async { self.fetchInfo() } }
        }
    }

    /// Each fetch keeps the player busy too, so rarely unless someone looks.
    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: isWatched ? 2 : 300, repeats: true) {
            [weak self] _ in
            guard let self, Date() >= ignorePolledVolumeUntil else { return }
            fetchInfo()
        }
        timer?.tolerance = isWatched ? 0.2 : 60
    }

    func switchPlayer(to newPreference: PreferredPlayer) {
        let (newController, newType) = Self.selectController(
            for: newPreference,
            preferences: preferences
        )
        controller = newController
        playerType = newType
        fetchInfo()
    }

    /// "Automatic" also means the player that is opened later.
    private func followRunningPlayer() {
        guard preferences.preferredMusicApp == .automatic else { return }
        let (newController, newType) = Self.selectController(
            for: .automatic, preferences: preferences)
        if newType != playerType { (controller, playerType) = (newController, newType) }
    }

    private static func selectController(
        for preference: PreferredPlayer,
        preferences: MusicPlayerPreferencesModel
    ) -> (
        MusicPlayerController, PlayerType
    ) {
        let spotifyInstalled = isAppInstalled("com.spotify.client")
        let appleMusicInstalled = isAppInstalled("com.apple.Music")
        let spotifyRunning = isAppRunning("com.spotify.client")
        let appleMusicRunning = isAppRunning("com.apple.Music")

        switch preference {
        case .appleMusic:
            return (AppleMusicController(), .appleMusic)
        case .spotify:
            return (SpotifyController(preferences: preferences), .spotify)
        case .automatic:
            if spotifyRunning {
                return (SpotifyController(preferences: preferences), .spotify)
            } else if appleMusicRunning {
                return (AppleMusicController(), .appleMusic)
            } else if spotifyInstalled {
                return (SpotifyController(preferences: preferences), .spotify)
            } else if appleMusicInstalled {
                return (AppleMusicController(), .appleMusic)
            } else {
                return (SpotifyController(preferences: preferences), .spotify)
            }
        }
    }

    private static func isAppInstalled(_ bundleIdentifier: String) -> Bool {
        return NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) != nil
    }

    private static func isAppRunning(_ bundleIdentifier: String) -> Bool {
        return NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        ).count > 0
    }

    func fetchInfo() {
        // A like that is confirmed while we read makes the answer outdated
        let mayBeOutdated = isLikePending
        guard let info = controller.fetchNowPlayingInfo() else {
            reset()
            return
        }

        let displayText = computeDisplayText(from: info)

        DispatchQueue.main.async {
            self.title = displayText.title
            self.artist = displayText.artist
            self.isPlaying = self.expectedIsPlaying ?? info.isPlaying
            self.imageURL = info.imageURL
            self.totalTime = info.totalTime
            self.currentTime = info.currentTime
            self.image = info.image
            if !mayBeOutdated, !self.isLikePending {
                self.isLiked = info.isLiked
            }
            self.longFormInfo = info.longFormInfo
            if Date() >= self.ignorePolledVolumeUntil {
                self.volume = info.volume.map(Double.init)
                // Not while dragging, so that dragging to 0 can be undone, too.
                if let volume = self.volume { self.rememberVolume(volume) }
                self.lastSentVolume = nil
            }

            NotificationCenter.default.post(
                name: .contentModelDidUpdate,
                object: nil
            )
        }
    }

    func togglePlayPause() {
        // Assume it works, so the buttons react immediately
        if isPlaying {
            currentTime += Date().timeIntervalSince(currentTimeDate)
        } else {
            currentTimeDate = Date()
        }
        isPlaying.toggle()
        notifyModelUpdate()

        // The player needs a moment, and reports its old state until then
        let expected = isPlaying
        expectedIsPlaying = expected
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard self.expectedIsPlaying == expected else { return }
            self.expectedIsPlaying = nil
            self.fetchInfo()
        }

        DispatchQueue.main.async {
            self.controller.togglePlayPause()
        }
    }

    func skipForward() {
        controller.skipForward()
        delayedFetch()
    }

    func skipBack() {
        controller.skipBack()
        delayedFetch()
    }

    func toggleLiked() {
        switch isLiked {
        case true?: unlikeTrack()
        case false?: likeTrack()
        case nil: changeLiked(to: nil, with: controller.toggleLiked)
        }
    }

    func likeTrack() {
        changeLiked(to: true, with: controller.likeTrack)
    }

    func unlikeTrack() {
        changeLiked(to: false, with: controller.unlikeTrack)
    }

    private func changeLiked(
        to newValue: Bool?,
        with request: (@escaping () -> Void) -> Void
    ) {
        guard !isLikePending else { return }

        // Immediately update like status for UI responsiveness
        isLiked = newValue
        isLikePending = true
        notifyModelUpdate()

        request { [weak self] in
            self?.isLikePending = false
            self?.fetchInfo()
        }
    }

    func updatePlaybackPosition(to seconds: Double) {
        controller.updatePlaybackPosition(to: seconds)
        self.currentTime = seconds
    }

    func openMusicApp() {
        controller.openApp()
    }

    func setVolume(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 100)
        volume = clamped
        ignorePolledVolumeUntil = Date().addingTimeInterval(1.5)

        // Slider ticks map to the same integer many times; send only changes.
        let rounded = Int(clamped.rounded())
        guard rounded != lastSentVolume else { return }
        lastSentVolume = rounded
        controller.setVolume(rounded)
    }

    /// Spotify often reports one less than it was set to, which would add up.
    private func rememberVolume(_ volume: Double) {
        if volume > 0, abs(volume - volumeBeforeMute) > 1 { volumeBeforeMute = volume }
    }

    func toggleMute() {
        guard let current = volume else { return }
        if current > 0 {
            rememberVolume(current)
            setVolume(0)
        } else {
            setVolume(volumeBeforeMute)
        }
    }

    private func delayedFetch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.fetchInfo()
        }
    }
    
    private func notifyModelUpdate() {
        NotificationCenter.default.post(
            name: .contentModelDidUpdate,
            object: nil
        )
    }

    private func reset() {
        DispatchQueue.main.async {
            self.title = ""
            self.artist = ""
            self.isPlaying = false
            self.imageURL = nil
            self.currentTime = 0
            self.totalTime = 1
            self.image = nil
            self.longFormInfo = nil
            self.volume = nil
            self.notifyModelUpdate()
        }
    }

    private func computeDisplayText(from info: PlaybackInfo)
        -> (artist: String, title: String)
    {
        guard let longFormInfo = info.longFormInfo else {
            return (info.artist, info.title)
        }

        let authorText = longFormInfo.authors.joined(separator: ", ")
        let baseTitle =
            longFormInfo.title.isEmpty ? info.title : longFormInfo.title
        let segmentTitle = longFormInfo.segmentTitle?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        let titleText: String
        switch preferences.longFormTitleStyle {
        case .titleOnly:
            titleText = baseTitle
        case .segmentOnly:
            titleText = segmentTitle?.isEmpty == false ? segmentTitle!
                : baseTitle
        case .titleAndSegment:
            if let segment = segmentTitle,
                !segment.isEmpty,
                segment.caseInsensitiveCompare(baseTitle) != .orderedSame
            {
                titleText = "\(baseTitle) — \(segment)"
            } else {
                titleText = baseTitle
            }
        }

        let artistText = authorText.isEmpty ? info.artist : authorText

        return (artistText, titleText)
    }
}

func runAppleScript(_ script: String) -> String? {
    NSAppleScript(source: script).flatMap(runAppleScript)
}

func runAppleScript(_ script: NSAppleScript) -> String? {
    var error: NSDictionary?
    return script.executeAndReturnError(&error).stringValue
}

func openApp(bundleIdentifier: String) {
    guard
        let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        )
    else {
        print("App with bundle ID \(bundleIdentifier) not found.")
        return
    }

    let config = NSWorkspace.OpenConfiguration()
    NSWorkspace.shared.openApplication(at: url, configuration: config) {
        app,
        error in
        if let error = error {
            print("Failed to open app: \(error.localizedDescription)")
        }
    }
}
