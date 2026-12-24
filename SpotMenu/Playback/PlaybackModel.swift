import Combine
import SwiftUI

extension Notification.Name {
    static let contentModelDidUpdate = Notification.Name(
        "PlaybackModelDidUpdate"
    )
    static let trackDetailsDidLoad = Notification.Name("SpotifyTrackDetailsDidLoad")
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

enum LongFormKind {
    case audiobook
    case podcastEpisode
}

struct LongFormInfo {
    let kind: LongFormKind
    let title: String  // book or show title
    let authors: [String]  // authors or publisher
    let segmentTitle: String?  // chapter or episode title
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

@MainActor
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
    var controller: MusicPlayerController?
    private var timer: Timer?
    let cider: CiderSession
    let spotifast = SpotifastSession()

    private var cancellable: AnyCancellable?

    // While the user adjusts volume, polled values (and polling itself, which
    // blocks the main thread) are skipped so the slider doesn't jump or stutter.
    private var ignorePolledVolumeUntil = Date.distantPast
    private var lastSentVolume: Int?
    private var volumeBeforeMute: Double = 50

    var playerIcon: Image {
        switch playerType {
        case .appleMusic: return Image("AppleMusicIcon")
        case .spotify: return Image("SpotifyIcon")
        case .spotifast: return Image(systemName: "bolt.circle.fill")
        case .cider: return Image(systemName: "c.circle.fill")
        }
    }

    var isLikingImplemented: Bool { playerType != .appleMusic }
    var usesPlayerLiking: Bool { playerType == .cider || playerType == .spotifast }

    init(preferences: MusicPlayerPreferencesModel) {
        self.preferences = preferences
        self.cider = CiderSession(preferences: preferences)

        let (controller, type) = Self.selectController(
            for: preferences.preferredMusicApp,
            preferences: preferences
        )
        self.controller = controller
        self.playerType = type

        cider.onPlayback = { [weak self] info, trackChanged in
            guard let self, self.playerType == .cider else { return }
            self.apply(info, trackChanged: trackChanged)
        }
        spotifast.onPlayback = { [weak self] info in
            guard let self, self.playerType == .spotifast else { return }
            self.apply(info)
        }
        startSelectedPlayer()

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
                MainActor.assumeIsolated { if self?.controller != nil { self?.fetchInfo() } }
            }
        }

        NotificationCenter.default.addObserver(
            forName: .trackDetailsDidLoad, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { if self?.controller != nil { self?.fetchInfo() } }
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
        cider = CiderSession(preferences: preferences)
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

    func switchPlayer(to newPreference: PreferredPlayer) {
        expectedIsPlaying = nil
        isLikePending = false
        ignorePolledVolumeUntil = .distantPast
        lastSentVolume = nil
        timer?.invalidate()
        timer = nil
        cider.stop()
        spotifast.stop()
        let (newController, newType) = Self.selectController(
            for: newPreference,
            preferences: preferences
        )
        controller = newController
        playerType = newType
        startSelectedPlayer()
    }

    private func startSelectedPlayer() {
        if playerType == .spotifast {
            reset()
            spotifast.start()
        } else if playerType == .cider {
            reset()
            cider.start()
        } else {
            fetchInfo()
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, Date() >= self.ignorePolledVolumeUntil else { return }
                    self.fetchInfo()
                }
            }
        }
    }

    private static func selectController(
        for preference: PreferredPlayer,
        preferences: MusicPlayerPreferencesModel
    ) -> (
        MusicPlayerController?, PlayerType
    ) {
        let spotifyInstalled = isAppInstalled("com.spotify.client")
        let spotifastInstalled = isAppInstalled("rocks.spotifast.Spotifast")
        let appleMusicInstalled = isAppInstalled("com.apple.Music")
        let ciderInstalled = isAppInstalled("sh.cider.genten.mac")
        let spotifyRunning = isAppRunning("com.spotify.client")
        let spotifastRunning = isAppRunning("rocks.spotifast.Spotifast")
        let appleMusicRunning = isAppRunning("com.apple.Music")
        let ciderRunning = isAppRunning("sh.cider.genten.mac")

        switch preference {
        case .appleMusic:
            return (AppleMusicController(), .appleMusic)
        case .spotify:
            return (SpotifyController(preferences: preferences), .spotify)
        case .spotifast:
            return (nil, .spotifast)
        case .cider:
            return (nil, .cider)
        case .automatic:
            if spotifastRunning {
                return (nil, .spotifast)
            } else if spotifyRunning {
                return (SpotifyController(preferences: preferences), .spotify)
            } else if appleMusicRunning {
                return (AppleMusicController(), .appleMusic)
            } else if ciderRunning {
                return (nil, .cider)
            } else if spotifastInstalled {
                return (nil, .spotifast)
            } else if spotifyInstalled {
                return (SpotifyController(preferences: preferences), .spotify)
            } else if appleMusicInstalled {
                return (AppleMusicController(), .appleMusic)
            } else if ciderInstalled {
                return (nil, .cider)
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
        if playerType == .spotifast { spotifast.refresh(); return }
        if playerType == .cider {
            cider.refresh()
            return
        }
        guard let info = controller?.fetchNowPlayingInfo() else {
            reset()
            return
        }

        apply(info)
    }

    private func apply(_ info: PlaybackInfo?, trackChanged: Bool = true) {
        guard let info else { reset(); return }
        let displayText = computeDisplayText(from: info)

        title = displayText.title
        artist = displayText.artist
        isPlaying = expectedIsPlaying ?? info.isPlaying
        if trackChanged { imageURL = info.imageURL }
        totalTime = info.totalTime
        currentTime = info.currentTime
        image = info.image
        if !isLikePending { isLiked = info.isLiked }
        if Date() >= ignorePolledVolumeUntil {
            volume = info.volume.map(Double.init)
            if let volume { rememberVolume(volume) }
            lastSentVolume = nil
        }
        longFormInfo = info.longFormInfo
        notifyModelUpdate()
    }

    func togglePlayPause() {
        if playerType == .spotifast { spotifast.control(["play-pause"]); return }
        if playerType == .cider { cider.control(.toggle); return }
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
            self.controller?.togglePlayPause()
        }
    }

    func skipForward() {
        if playerType == .spotifast { spotifast.control(["next"]); return }
        if playerType == .cider { cider.control(.next); return }
        controller?.skipForward()
        delayedFetch()
    }

    func skipBack() {
        if playerType == .spotifast { spotifast.control(["previous"]); return }
        if playerType == .cider { cider.control(.previous); return }
        controller?.skipBack()
        delayedFetch()
    }

    func openMusicApp() {
        if playerType == .spotifast { openApp(bundleIdentifier: "rocks.spotifast.Spotifast"); return }
        if playerType == .cider { openApp(bundleIdentifier: "sh.cider.genten.mac"); return }
        controller?.openApp()
    }

    func setVolume(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 100)
        volume = clamped
        ignorePolledVolumeUntil = Date().addingTimeInterval(1.5)

        // Slider ticks map to the same integer many times; send only changes.
        let rounded = Int(clamped.rounded())
        guard rounded != lastSentVolume else { return }
        lastSentVolume = rounded
        controller?.setVolume(rounded)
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
        title = ""
        artist = ""
        isPlaying = false
        imageURL = nil
        currentTime = 0
        totalTime = 1
        image = nil
        longFormInfo = nil
        isLiked = nil
        volume = nil
        notifyModelUpdate()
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
            titleText =
                segmentTitle?.isEmpty == false
                ? segmentTitle!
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

extension PlaybackModel {
    func toggleLiked() {
        guard isLikingImplemented else { return }
        if playerType == .spotifast { spotifast.control(["like"]); return }
        if playerType == .cider {
            guard let isLiked else { return }
            cider.setFavorite(!isLiked)
            return
        }
        guard let controller else { return }
        switch isLiked {
        case true?: unlikeTrack()
        case false?: likeTrack()
        case nil: changeLiked(to: nil, with: controller.toggleLiked)
        }
    }

    func likeTrack() {
        guard isLikingImplemented else { return }
        if playerType == .spotifast { spotifast.control(["like"], desiredLike: true); return }
        if playerType == .cider { cider.setFavorite(true); return }
        guard let controller else { return }
        changeLiked(to: true, with: controller.likeTrack)
    }

    func unlikeTrack() {
        guard isLikingImplemented else { return }
        if playerType == .spotifast { spotifast.control(["like"], desiredLike: false); return }
        if playerType == .cider { cider.setFavorite(false); return }
        guard let controller else { return }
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
        if playerType == .spotifast { spotifast.seek(to: seconds); return }
        if playerType == .cider { cider.seek(to: seconds); return }
        controller?.updatePlaybackPosition(to: seconds)
        self.currentTime = seconds
    }
}

func runAppleScript(_ script: String) -> String? {
    var error: NSDictionary?
    if let scriptObject = NSAppleScript(source: script) {
        let output = scriptObject.executeAndReturnError(&error)
        return output.stringValue
    }
    return nil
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
