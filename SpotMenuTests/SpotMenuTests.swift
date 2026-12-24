import AppKit
import SwiftUI
import Testing
@testable import SpotMenu

struct StatusItemVisibilityTests {
    private func shows(
        liveActivity: Bool = false, hides: Bool = true, idleFor: TimeInterval = 60,
        isOpen: Bool = false
    ) -> Bool {
        AppDelegate.showsStatusItem(
            usesLiveActivity: liveActivity, hidesWhenNotPlaying: hides,
            idleFor: idleFor, isOpen: isOpen)
    }

    @Test func hidesOnlyWhenAskedAndIdle() {
        #expect(shows(hides: false))
        #expect(!shows())
        #expect(shows(idleFor: 0))  // playing
        #expect(shows(idleFor: 2))  // just paused
    }

    @Test func staysWhileItsPopoverIsOpen() {
        #expect(shows(isOpen: true))
    }

    @Test func liveActivityStandsInForIt() {
        #expect(!shows(liveActivity: true, hides: false, idleFor: 0))
    }
}

struct LiveActivityStepTests {
    private let playing = NowPlayingState(title: "A", artist: "B", isPlaying: true)
    private let paused = NowPlayingState(title: "A", artist: "B", isPlaying: false)

    private func next(
        _ wanted: NowPlayingState?, _ shown: NowPlayingState?,
        age: TimeInterval = 0, dismissed: Bool = false
    ) -> LiveActivityStep {
        .next(wanted: wanted, shown: shown, age: age, dismissed: dismissed)
    }

    @Test func startsOnlyWhenPlaying() {
        #expect(next(playing, nil) == .start)
        #expect(next(paused, nil) == .nothing)
        #expect(next(nil, nil) == .nothing)
    }

    @Test func staysAwayAfterUserRemovedIt() {
        #expect(next(playing, nil, dismissed: true) == .nothing)
    }

    @Test func updatesOnlyOnChange() {
        #expect(next(playing, playing) == .nothing)
        #expect(next(paused, playing) == .update)
    }

    @Test func playingOnIsNotAChangeButSeekingIs() {
        var later = playing
        later.date += 60
        later.elapsed += 60
        #expect(next(later, playing) == .nothing)
        later.elapsed += 30
        #expect(next(later, playing) == .update)
    }

    @Test func endsWhenPlayerQuits() {
        #expect(next(nil, playing) == .end)
    }

    @Test func renewsBeforeTheEightHourLimit() {
        #expect(next(playing, playing, age: LiveActivityStep.renewAfter) == .start)
        #expect(LiveActivityStep.renewAfter < 8 * 60 * 60)
    }
}

struct ArtworkColorTests {
    /// Left half gray, right half `color`.
    private func image(_ color: NSColor) -> CGImage {
        let context = CGContext(
            data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 20, y: 0, width: 20, height: 40))
        return context.makeImage()!
    }

    @Test func picksTheColorfulPart() {
        let blue = LiveActivityArtwork.mainColor(
            of: image(NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)))
        #expect(abs(blue.hue - 2.0 / 3) < 0.02)
        #expect(blue.saturation > 0.8)
        let gray = LiveActivityArtwork.mainColor(
            of: image(NSColor(deviceRed: 0.2, green: 0.2, blue: 0.2, alpha: 1)))
        #expect(gray.saturation < 0.05)
    }
}

struct LiveActivityPillTests {
    @Test func keepsItsSizeWhileTheCardIsOpen() {
        let shown = NowPlayingState(
            title: "Aire", artist: "Mecano", isPlaying: true, pill: PillLayout(textWidth: 40))
        let next = NowPlayingState(
            title: "Barco a Venus", artist: "Mecano", isPlaying: false,
            pill: PillLayout(showsTitle: false, textWidth: 80))
        func wanted(isHidden: Bool, isOpen: Bool) -> NowPlayingState? {
            LiveActivityStep.wanted(next, shown: shown, isHidden: isHidden, isOpen: isOpen)
        }
        #expect(wanted(isHidden: false, isOpen: true)?.pill == shown.pill)
        #expect(wanted(isHidden: false, isOpen: true)?.title == "Barco a Venus")
        #expect(wanted(isHidden: true, isOpen: true)?.pill == shown.pill)
        #expect(wanted(isHidden: false, isOpen: false)?.pill == next.pill)
        #expect(wanted(isHidden: true, isOpen: false) == nil)
    }
}

struct LiveActivityScrubberTests {
    @Test func followsTheMouseAndStaysInsideTheBar() {
        // As measured on macOS 27.3
        let bar = LiveActivityScrubber.bar(
            inWindow: CGRect(x: 2444, y: 31, width: 408, height: 960))
        #expect(bar.midY == 119)
        #expect(abs(LiveActivityScrubber.fraction(at: bar.midX, in: bar) - 0.5) < 0.001)
        #expect(LiveActivityScrubber.fraction(at: 0, in: bar) == 0)
        #expect(LiveActivityScrubber.fraction(at: 9999, in: bar) == 1)
    }

    @Test func knowsClicksOnTheSong() {
        let song = LiveActivityScrubber.song(
            inWindow: CGRect(x: 2444, y: 31, width: 408, height: 960))
        // Clicks on the artwork that macOS missed
        for click in [CGPoint(x: 2546, y: 86), CGPoint(x: 2606, y: 64), CGPoint(x: 2576, y: 66)] {
            #expect(song.contains(click))
        }
        // The play button and the space beside the card
        #expect(!song.contains(CGPoint(x: 2648, y: 150)))
        #expect(!song.contains(CGPoint(x: 2470, y: 70)))
    }

    @Test func onlyLongTextScrolls() {
        let short = ["Mecano", "Aire"]
        let long = ["Mía Berlín", "Cuando aún sonaba nuestra canción"]
        #expect(LiveActivityLine.scrollSteps(pill: short, card: short) == 0)
        #expect(LiveActivityLine.scrollSteps(pill: long, card: []) >= 2)
        #expect(LiveActivityLine.scrollSteps(pill: [], card: []) == 0)
    }

    @Test func ordersTheLines() {
        func order(_ title: String, _ artist: String, titleFirst: Bool) -> [String] {
            LiveActivityLine.order(title: title, artist: artist, titleFirst: titleFirst)
        }
        #expect(order("Aire", "Mecano", titleFirst: false) == ["Mecano", "Aire"])
        #expect(order("Aire", "Mecano", titleFirst: true) == ["Aire", "Mecano"])
        #expect(order("Aire", "", titleFirst: false) == ["Aire"])
    }
}

@MainActor
struct StatusItemTextTests {
    private func text(artist: Bool = true, titleFirst: Bool) -> String {
        let model = StatusItemModel()
        model.artist = "Artist"
        model.title = "Title"
        return model.buildText(
            displayOptions: .init(
                showIcon: false, showHeartIcon: false, showMusicIcon: false, showCompact: false,
                showText: true, showArtist: artist, showTitle: true, showTitleFirst: titleFirst,
                maxStatusItemWidth: 300),
            font: .systemFont(ofSize: 13))
    }

    @Test func titleCanComeFirst() {
        #expect(text(titleFirst: false) == "Artist - Title")
        #expect(text(titleFirst: true) == "Title - Artist")
        #expect(text(artist: false, titleFirst: true) == "Title")
    }
}

struct PopoverPlacementTests {
    private let left = NSRect(x: -1470, y: 70, width: 1470, height: 956)
    private let main = NSRect(x: 0, y: 0, width: 3440, height: 1440)
    private let button = NSRect(x: 3000, y: 1410, width: 100, height: 30)

    private func anchor(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        PopoverManager.anchor(button: button, mouse: NSPoint(x: x, y: y), screens: [main, left])
    }

    @Test func opensOnTheClickedScreen() {
        #expect(anchor(-300, 1010) == NSPoint(x: -300, y: 1010))
        #expect(anchor(-300, 1026) == NSPoint(x: -300, y: 1026))  // the very top
    }

    @Test func opensBelowTheButtonOtherwise() {
        let middle = NSPoint(x: 3050, y: 1425)
        #expect(anchor(3010, 1430) == middle)
        #expect(anchor(-300, 500) == middle)  // opened without the mouse
    }
}

@MainActor
struct ClientIDTests {
    @Test func changingItLogsOut() async {
        let defaults = UserDefaults.standard
        let keys = ["spotify.clientID", "dev.accessToken", "dev.refreshToken", "tokenExpiry"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }

        defaults.set("old", forKey: "spotify.clientID")
        defaults.set("token", forKey: "dev.accessToken")
        defaults.set("token", forKey: "dev.refreshToken")
        defaults.set(Date.distantFuture, forKey: "tokenExpiry")
        func isLoggedIn() async -> Bool {
            await withCheckedContinuation { answer in
                SpotifyAuthManager.shared.checkAuthenticationStatus { answer.resume(returning: $0) }
            }
        }

        let model = MusicPlayerPreferencesModel()
        model.spotifyClientID = "old"
        #expect(await isLoggedIn())
        model.spotifyClientID = "new"
        #expect(await !isLoggedIn())
    }
}

struct LocalFileCoverTests {
    private func score(_ artists: [String], _ duration: Double?) -> Int {
        LocalFileCover.score(
            artists: artists, duration: duration, wantedArtist: "Karina", wantedDuration: 226.5)
    }

    @Test func prefersTheSameSong() {
        #expect(score(["KARINA"], 226) == 2)
        #expect(score(["KARINA"], 180) == 1)
        #expect(score([], 226) == 1)  // no tags
        #expect(score(["Someone Else"], 180) == 0)
        #expect(score([], nil) == 0)
    }

    @Test func titlesCannotBreakTheQuery() {
        let query = LocalFileCover.query(title: #"Who? "A*" \"#)
        #expect(query.contains(#"kMDItemTitle == "Who\? \"A\*\" \\"cd"#))
        #expect(MDQueryCreate(nil, query as CFString, nil, nil) != nil)
    }
}

struct SpotifyErrorTests {
    private func reason(_ status: Int, _ body: String) -> String {
        SpotifyAuthManager.reason(
            Data(body.utf8),
            HTTPURLResponse(
                url: URL(string: "https://api.spotify.com")!, statusCode: status,
                httpVersion: nil, headerFields: nil),
            nil)
    }

    @Test func saysWhatSpotifySaid() {
        #expect(
            reason(403, #"{"error":{"status":403,"message":"Forbidden"}}"#)
                .hasSuffix("(403): Forbidden"))
        #expect(
            reason(400, #"{"error":"invalid_grant","error_description":"Bad verifier"}"#)
                .hasSuffix("(400): Bad verifier"))
        #expect(reason(403, "User not registered").hasSuffix("(403): User not registered"))
        #expect(reason(502, "<html>").hasSuffix("(502): No reason given"))
    }
}

/// Confirms the like while the model is still reading the old state.
private final class SlowPlayer: MusicPlayerController {
    var isLiked = false
    var confirm: (() -> Void)?

    func fetchNowPlayingInfo() -> PlaybackInfo? {
        if let confirm = confirm {
            self.confirm = nil
            DispatchQueue.main.async {
                self.isLiked = true
                confirm()
            }
        }
        return PlaybackInfo(
            artist: "A", title: "B", isPlaying: true, imageURL: nil, totalTime: 1,
            currentTime: 0, image: nil, isLiked: isLiked, longFormInfo: nil, volume: volume)
    }

    var volume: Int? = 80
    func setVolume(_ volume: Int) { self.volume = volume }

    func likeTrack(completion: @escaping () -> Void) { confirm = completion }
    func toggleLiked(completion: @escaping () -> Void) {}
    var unlikes = 0
    func unlikeTrack(completion: @escaping () -> Void) { unlikes += 1 }
    func togglePlayPause() {}
    func skipForward() {}
    func skipBack() {}
    func updatePlaybackPosition(to seconds: Double) {}
    func openApp() {}
}

@MainActor
struct LikeTests {
    @Test func heartDoesNotFlickerWhenConfirmed() async throws {
        let model = PlaybackModel(example: Image(systemName: "music.note"), preferences: MusicPlayerPreferencesModel())
        let player = SlowPlayer()
        model.controller = player
        try await Task.sleep(for: .milliseconds(300))

        model.likeTrack()
        var seen: [Bool?] = []
        let watcher = model.$isLiked.sink { seen.append($0) }
        model.fetchInfo()
        try await Task.sleep(for: .milliseconds(300))
        watcher.cancel()

        #expect(!seen.contains(false))
        #expect(model.isLiked == true)

        // Not a toggle: Spotify may still say that the song isn't liked
        model.toggleLiked()
        #expect(player.unlikes == 1)
    }

    @Test func unmuteRestoresTheVolumeBeforeTheDrag() async throws {
        let model = PlaybackModel(example: Image(systemName: "music.note"), preferences: MusicPlayerPreferencesModel())
        let player = SlowPlayer()
        model.controller = player
        model.fetchInfo()
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.volume == 80)
        // Spotify rounds down
        player.volume = 79
        model.fetchInfo()
        try await Task.sleep(for: .milliseconds(300))

        for volume in [40.0, 3, 0] { model.setVolume(volume) }
        #expect(player.volume == 0)
        model.toggleMute()
        #expect(player.volume == 80)
        model.toggleMute()
        #expect(player.volume == 0)
    }
}

struct PanelPositionTests {
    @Test func snapsToTheNearestPosition() {
        typealias Position = PlaybackAppearancePreferencesModel.PanelPosition
        #expect(Position.nearest(to: -500) == .top)
        #expect(Position.nearest(to: 30) == .top)
        #expect(Position.nearest(to: 80) == .middle)
        #expect(Position.nearest(to: 120) == .bottom)
        #expect(Position.nearest(to: 900) == .bottom)
    }
}

struct WelcomeTests {
    @Test func onlyExistingUsersKeepTheOldDefaults() throws {
        let domain = "WelcomeTests"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }

        #expect(Welcome.prepare(defaults, isUpdate: false) == .newUser)
        #expect(defaults.object(forKey: "playback.design") == nil)
        #expect(Welcome.prepare(defaults, isUpdate: true) == nil)

        defaults.removePersistentDomain(forName: domain)
        defaults.set(true, forKey: "musicPlayer.showTitleFirst")
        #expect(Welcome.prepare(defaults, isUpdate: true) == .update)
        #expect(defaults.string(forKey: "playback.design") == "Original")
        #expect(defaults.object(forKey: "playback.showVolumeControl") as? Bool == false)
        // Their own choice stays
        #expect(defaults.bool(forKey: "musicPlayer.showTitleFirst"))
    }
}

struct HidingDefaultsTests {
    @Test func followTheLiveActivityUntilChosen() throws {
        guard MenuBarPreferencesModel.hasLiveActivity else { return }
        let defaults = UserDefaults.standard
        let keys = [
            "menuBar.useLiveActivity", "menuBar.hideLiveActivityWhenPaused",
            "menuBar.hideArtistWhenPaused", "menuBar.hideTitleWhenPaused",
        ]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }

        let model = MenuBarPreferencesModel()
        #expect(!model.hideWhenNotPlaying)
        model.useLiveActivity = true
        #expect(model.hideWhenNotPlaying && model.hideArtistWhenPaused && model.hideTitleWhenPaused)
        #expect(MenuBarPreferencesModel().hideWhenNotPlaying)

        // A choice stays
        model.hideArtistWhenPaused = true
        model.useLiveActivity = false
        #expect(!model.hideWhenNotPlaying && model.hideArtistWhenPaused)
        #expect(!MenuBarPreferencesModel().hideWhenNotPlaying)
    }
}

private final class CiderRequestStub: URLProtocol {
    static var handle: ((URLRequest) -> (Int, Data))?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handle = Self.handle, let url = request.url else { return }
        let (status, data) = handle(request)
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func requestBody(_ request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var bytes = [UInt8](repeating: 0, count: 4096)
    let count = stream.read(&bytes, maxLength: bytes.count)
    return Data(bytes.prefix(max(0, count)))
}

@Suite(.serialized)
struct SpotMenuTests {
    @Test @MainActor func spotifastLikedIconDoesNotRequireSpotifyLiking() {
        let defaults = UserDefaults.standard
        let keys = ["musicPlayer.preferredMusicApp", "musicPlayer.likingEnabled", "menuBar.showIsLikedIcon"]
        let savedValues = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, savedValues) { defaults.set(value, forKey: key) }
        }
        let music = MusicPlayerPreferencesModel()
        music.preferredMusicApp = .spotifast
        music.likingEnabled = false
        let playback = PlaybackModel(preferences: music)
        defer { playback.spotifast.stop() }
        let menu = MenuBarPreferencesModel()
        menu.showIsLikedIcon = true
        let status = StatusItemModel()
        status.isLiked = true
        #expect(
            status.computeDisplayOptions(
                menuBarPreferencesModel: menu,
                musicPlayerPreferencesModel: music, playbackModel: playback
            ).showHeartIcon)
        menu.showIsLikedIcon = false
        #expect(
            !status.computeDisplayOptions(
                menuBarPreferencesModel: menu,
                musicPlayerPreferencesModel: music, playbackModel: playback
            ).showHeartIcon)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SPOTMENU_LIVE_SPOTIFAST"] == "1"))
    func spotifastBridgeReadsLivePlayer() async throws {
        let output = try await SpotifastBridge.run(["now-playing", "--raw"])
        let info = try #require(SpotifastSnapshot.parse(output))
        #expect(!info.title.isEmpty)
        #expect(info.totalTime > 0)
        #expect(info.imageURL != nil)
        // Exercise a command without changing the listener's playback state.
        _ = try await SpotifastBridge.run([info.isPlaying ? "play" : "pause"])
        let refreshed = SpotifastSnapshot.parse(try await SpotifastBridge.run(["now-playing", "--raw"]))
        #expect(refreshed?.title == info.title)
        #expect(refreshed?.isPlaying == info.isPlaying)
    }

    @Test func spotifastSnapshotReadsMetadataAndMilliseconds() {
        let snapshot = SpotifastSnapshot.parse(
            "playing\tSong\tArtist One, Artist Two\tAlbum\t8278\t267880\t100\toff\toff\thttps://example.com/art.jpg\tyes\tThis computer\n"
        )
        #expect(snapshot?.title == "Song")
        #expect(snapshot?.artist == "Artist One, Artist Two")
        #expect(snapshot?.isPlaying == true)
        #expect(snapshot?.currentTime == 8.278)
        #expect(snapshot?.totalTime == 267.88)
        #expect(snapshot?.isLiked == true)
        #expect(snapshot?.imageURL?.absoluteString == "https://example.com/art.jpg")
    }

    @Test func spotifastSnapshotHandlesStoppedUnknownAndFutureFields() {
        #expect(SpotifastSnapshot.parse("stopped\n") == nil)
        #expect(SpotifastSnapshot.parse("playing\tIncomplete") == nil)
        let snapshot = SpotifastSnapshot.parse(
            "paused\tSong\tArtist\tAlbum\t10000\t5000\t100\toff\toff\t\tunknown\tDevice\tfuture-field\n"
        )
        #expect(snapshot?.isPlaying == false)
        #expect(snapshot?.currentTime == 5)
        #expect(snapshot?.imageURL == nil)
        #expect(snapshot?.isLiked == nil)
        #expect(
            SpotifastSnapshot.parse(
                "playing\tSong\tArtist\tAlbum\tNaN\t5000\t100\toff\toff\t\tno\tDevice"
            ) == nil)
    }

    @Test func spotifastBridgeAcceptsOnlyPlaybackCommands() {
        #expect(SpotifastBridgeCommand.isAllowed(["now-playing", "--raw"]))
        #expect(SpotifastBridgeCommand.isAllowed(["seek-to", "90"]))
        #expect(SpotifastBridgeCommand.isAllowed(["play-pause"]))
        #expect(!SpotifastBridgeCommand.isAllowed(["seek-to", "-1"]))
        #expect(!SpotifastBridgeCommand.isAllowed(["seek-to", "nan"]))
        #expect(!SpotifastBridgeCommand.isAllowed(["--verbose"]))
        #expect(!SpotifastBridgeCommand.isAllowed(["play", "unexpected"]))
        #expect(!SpotifastBridgeCommand.isAllowed(["sh", "-c", "echo unsafe"]))
    }

    @Test func ciderEndpointAcceptsOnlyLoopback() {
        #expect(CiderEndpoint(host: "127.0.0.1", port: 10767).url?.absoluteString == "http://127.0.0.1:10767")
        #expect(CiderEndpoint(host: "localhost", port: 10767).url?.host == "127.0.0.1")
        #expect(CiderEndpoint(host: "::1", port: 10767).url != nil)
        #expect(CiderEndpoint(host: "example.com", port: 10767).url == nil)
        #expect(CiderEndpoint(host: "127.0.0.1.evil.com", port: 10767).url == nil)
        #expect(CiderEndpoint(host: "127.0.0.1", port: 0).url == nil)
    }

    @Test func ciderSnapshotReadsArtworkAndTime() {
        let snapshot = CiderSnapshot.parse([
            "state": "playing",
            "nowPlaying": [
                "id": "song-1",
                "attributes": [
                    "name": "Track", "artistName": "Artist", "albumName": "Album",
                    "durationInMillis": 200_000, "inFavorites": true,
                    "artwork": ["url": "https://example.com/{w}x{h}.jpg"],
                ],
            ],
            "time": ["currentTime": 12.5, "duration": 200.0],
        ])
        #expect(snapshot.trackID == "song-1")
        #expect(snapshot.info?.isPlaying == true)
        #expect(snapshot.info?.title == "Track")
        #expect(snapshot.info?.currentTime == 12.5)
        #expect(snapshot.info?.totalTime == 200)
        #expect(snapshot.info?.isLiked == true)
        #expect(snapshot.info?.imageURL?.absoluteString == "https://example.com/300x300.jpg")
    }

    @Test func ciderStoppedSnapshotClearsTrack() {
        let snapshot = CiderSnapshot.parse(["state": "stopped", "nowPlaying": NSNull()])
        #expect(snapshot.trackID == nil)
        #expect(snapshot.info == nil)
    }

    @Test func ciderProgressResetsAndRejectsPreviousTrackTime() {
        var clock = CiderProgressClock()
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(
            clock.acceptSnapshot(
                trackID: "old", elapsed: 77, duration: 240,
                playing: true, at: start) == 77)
        clock.markTrackChange(at: start.addingTimeInterval(1))
        clock.markTrackChange(at: start.addingTimeInterval(1.05))
        #expect(clock.current(at: start.addingTimeInterval(1)) == 0)
        #expect(clock.shouldWaitForNewTrack("old", at: start.addingTimeInterval(1.1)))
        #expect(
            clock.acceptSnapshot(
                trackID: "new", elapsed: 77, duration: 260,
                playing: true, at: start.addingTimeInterval(1.2)) == 0)
        #expect(!clock.shouldWaitForNewTrack("new", at: start.addingTimeInterval(1.3)))
        #expect(clock.acceptTime(0.5, at: start.addingTimeInterval(1.5)) == 0.5)
        #expect(abs(clock.acceptTime(78, at: start.addingTimeInterval(1.6)) - 0.6) < 0.001)
        #expect(clock.current(at: start.addingTimeInterval(3.5)) == 2.5)
    }

    @Test func ciderProgressStartsAtActualPositionAndStopsWhenPaused() {
        var clock = CiderProgressClock()
        let start = Date(timeIntervalSince1970: 2_000)
        #expect(
            clock.acceptSnapshot(
                trackID: "song", elapsed: 31, duration: 100,
                playing: true, at: start) == 31)
        #expect(clock.current(at: start.addingTimeInterval(2)) == 33)
        #expect(clock.acceptTime(33, playing: false, at: start.addingTimeInterval(2)) == 33)
        #expect(clock.current(at: start.addingTimeInterval(5)) == 33)
    }

    @Test func ciderAutomixAcceptsNewSongOffsetAndLaterCorrectsDrift() {
        var clock = CiderProgressClock()
        let start = Date(timeIntervalSince1970: 3_000)
        _ = clock.acceptSnapshot(
            trackID: "old", elapsed: 260, duration: 300,
            playing: true, at: start)
        clock.markTrackChange(at: start.addingTimeInterval(1))
        #expect(
            clock.acceptSnapshot(
                trackID: "new", elapsed: 21, duration: 240,
                playing: true, at: start.addingTimeInterval(1.2)) == 21)
        #expect(clock.current(at: start.addingTimeInterval(3.2)) == 23)
        #expect(
            clock.acceptSnapshot(
                trackID: "new", elapsed: 30, duration: 240,
                playing: true, at: start.addingTimeInterval(31)) == 30)
    }

    @Test func ciderLiveUpdatesFallBackAfterPlayingEventSilence() {
        let start = Date(timeIntervalSince1970: 4_000)
        #expect(
            !CiderLiveUpdates.shouldMarkUnavailable(
                isPlaying: true, lastEventAt: nil, checkingSince: start,
                at: start.addingTimeInterval(5.9)))
        #expect(
            CiderLiveUpdates.shouldMarkUnavailable(
                isPlaying: true, lastEventAt: nil, checkingSince: start,
                at: start.addingTimeInterval(6)))
        #expect(
            !CiderLiveUpdates.shouldMarkUnavailable(
                isPlaying: false, lastEventAt: nil, checkingSince: start,
                at: start.addingTimeInterval(30)))
        #expect(
            !CiderLiveUpdates.shouldMarkUnavailable(
                isPlaying: true, lastEventAt: start.addingTimeInterval(10), checkingSince: start,
                at: start.addingTimeInterval(15)))
    }

    @Test func ciderLiveUpdatesPollQuicklyOnlyWithoutEvents() {
        #expect(CiderLiveUpdates.checking.snapshotInterval(connected: true) == 2)
        #expect(CiderLiveUpdates.unavailable.snapshotInterval(connected: true) == 2)
        #expect(CiderLiveUpdates.active.snapshotInterval(connected: true) == 30)
        #expect(CiderLiveUpdates.active.snapshotInterval(connected: false) == 15)
    }

    @Test func ciderRedirectIsNeverFollowed() {
        let delegate = CiderNoRedirect()
        let task = URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:10767/api/v2/playback")!)
        let response = HTTPURLResponse(
            url: task.originalRequest!.url!, statusCode: 302,
            httpVersion: nil, headerFields: ["Location": "https://example.com/"])!
        var redirectedRequest = URLRequest(url: URL(string: "https://example.com/")!)
        redirectedRequest.setValue("test-value", forHTTPHeaderField: "apptoken")
        var allowed: URLRequest?
        delegate.urlSession(
            .shared, task: task, willPerformHTTPRedirection: response,
            newRequest: redirectedRequest
        ) { allowed = $0 }
        #expect(allowed == nil)
    }

    @Test @MainActor func ciderAuthorizationRequestsPlaybackScopeWithoutToken() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CiderRequestStub.self]
        let session = URLSession(configuration: configuration)
        let rpc = CiderRPC(
            endpoint: CiderEndpoint(host: "127.0.0.1", port: 10767),
            token: "stored-value", session: session)
        CiderRequestStub.handle = { request in
            #expect(request.url?.path == "/api/v2/auth/request")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "apptoken") == nil)
            let bodyData: Data
            if let direct = request.httpBody {
                bodyData = direct
            } else if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let count = stream.read(&bytes, maxLength: bytes.count)
                bodyData = Data(bytes.prefix(max(0, count)))
            } else {
                bodyData = Data()
            }
            let body = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
            #expect(body?["app_name"] as? String == "SpotMenu")
            #expect(body?["scopes"] as? [String] == ["playback", "library"])
            return (200, Data("{\"data\":{\"token\":\"test-value\",\"scopes\":[\"playback\",\"library\"]}}".utf8))
        }
        defer { CiderRequestStub.handle = nil }
        #expect(try await rpc.authorize() == "test-value")
    }

    @Test @MainActor func ciderPreviousUsesDefaultBehavior() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CiderRequestStub.self]
        let rpc = CiderRPC(
            endpoint: CiderEndpoint(host: "127.0.0.1", port: 10767),
            session: URLSession(configuration: configuration))
        CiderRequestStub.handle = { request in
            #expect(request.url?.path == "/api/v2/playback/previous")
            #expect(request.httpMethod == "POST")
            let body: Data
            if let direct = request.httpBody {
                body = direct
            } else if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let count = stream.read(&bytes, maxLength: bytes.count)
                body = Data(bytes.prefix(max(0, count)))
            } else {
                body = Data()
            }
            let json = try? JSONSerialization.jsonObject(with: body) as? [String: Bool]
            #expect(json?["force"] == false)
            return (200, Data("{}".utf8))
        }
        defer { CiderRequestStub.handle = nil }
        try await rpc.control(.previous)
    }

    @Test @MainActor func ciderAuthorizationRequiresLibraryScopeForFavorites() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CiderRequestStub.self]
        let rpc = CiderRPC(
            endpoint: CiderEndpoint(host: "127.0.0.1", port: 10767),
            session: URLSession(configuration: configuration))
        CiderRequestStub.handle = { _ in
            (200, Data("{\"data\":{\"token\":\"test-value\",\"scopes\":[\"playback\"]}}".utf8))
        }
        defer { CiderRequestStub.handle = nil }
        do {
            _ = try await rpc.authorize()
            Issue.record("Authorization accepted a token without library scope")
        } catch CiderRPCError.denied {
            // A limited token must not replace the existing Keychain item.
        } catch {
            Issue.record("Unexpected authorization error")
        }
    }

    @Test @MainActor func ciderSeekAndFavoritesUseV2RPC() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CiderRequestStub.self]
        let rpc = CiderRPC(
            endpoint: CiderEndpoint(host: "127.0.0.1", port: 10767),
            token: "test-value", session: URLSession(configuration: configuration))
        CiderRequestStub.handle = { request in
            #expect(request.value(forHTTPHeaderField: "apptoken") == "test-value")
            switch (request.httpMethod, request.url?.path) {
            case ("POST", "/api/v2/playback/seek"):
                let json = try? JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Double]
                #expect(json?["position"] == 42.5)
                return (204, Data())
            case ("GET", "/api/v2/library/now-playing/status"):
                return (200, Data("{\"data\":{\"rating\":1,\"inLibrary\":false}}".utf8))
            case ("POST", "/api/v2/library/now-playing/love"),
                ("DELETE", "/api/v2/library/now-playing/rating"):
                return (204, Data())
            default:
                Issue.record("Unexpected Cider RPC request")
                return (404, Data())
            }
        }
        defer { CiderRequestStub.handle = nil }
        try await rpc.seek(to: 42.5)
        #expect(try await rpc.favoriteStatus())
        try await rpc.setFavorite(true)
        try await rpc.setFavorite(false)
    }
}
