import AppKit
import Testing
@testable import SpotMenu

struct StatusItemVisibilityTests {
    private func shows(
        liveActivity: Bool = false, hides: Bool = true, isPlaying: Bool = false,
        isOpen: Bool = false
    ) -> Bool {
        AppDelegate.showsStatusItem(
            usesLiveActivity: liveActivity, hidesWhenNotPlaying: hides,
            isPlaying: isPlaying, isOpen: isOpen)
    }

    @Test func hidesOnlyWhenAskedAndIdle() {
        #expect(shows(hides: false))
        #expect(!shows())
        #expect(shows(isPlaying: true))
    }

    @Test func staysWhileItsPopoverIsOpen() {
        #expect(shows(isOpen: true))
    }

    @Test func liveActivityStandsInForIt() {
        #expect(!shows(liveActivity: true, hides: false, isPlaying: true))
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

    @Test func savesTheMiddleAndMirrorsIt() throws {
        // Left half gray, right half blue, with the sides cut off
        let wide = try #require(
            CIContext().createCGImage(
                CIImage(cgImage: image(NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1))),
                from: CGRect(x: 0, y: 10, width: 40, height: 20)))
        func saturation(atX x: CGFloat, mirrored: Bool) throws -> Double {
            let square = try #require(LiveActivityArtwork.square(wide, mirrored: mirrored))
            #expect(square.width == 112 && square.height == 112)
            let part = try #require(
                square.cropping(to: CGRect(x: x, y: 40, width: 20, height: 20)))
            return LiveActivityArtwork.mainColor(of: part).saturation
        }
        #expect(try saturation(atX: 5, mirrored: false) < 0.1)
        #expect(try saturation(atX: 85, mirrored: false) > 0.8)
        #expect(try saturation(atX: 5, mirrored: true) > 0.8)
        #expect(try saturation(atX: 85, mirrored: true) < 0.1)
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

    @MainActor @Test func movingTextIsNotThinner() throws {
        let view = MovingTextView(frame: NSRect(x: 0, y: 0, width: 60, height: 16))
        view.appearance = NSAppearance(named: .darkAqua)
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        view.show("Bohemian Rhapsody", font)
        let picture = try #require(view.picture(width: 120, scale: 2))
        #expect(picture.width == 540 && picture.height == 32)

        func ink(_ draw: (CGContext) -> Void) -> Int {
            var pixels = [UInt8](repeating: 0, count: 540 * 32 * 4)
            let context = CGContext(
                data: &pixels, width: 540, height: 32, bitsPerComponent: 8, bytesPerRow: 540 * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            draw(context)
            return stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
        }
        let unsmoothed = ink { context in
            context.setShouldSmoothFonts(false)
            context.scaleBy(x: 2, y: 2)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let text = NSAttributedString(
                string: "Bohemian Rhapsody",
                attributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: 0.85)])
            for x in [0, 150] { text.draw(at: CGPoint(x: x, y: 0)) }
            NSGraphicsContext.restoreGraphicsState()
        }
        let ours = ink { $0.draw(picture, in: CGRect(x: 0, y: 0, width: 540, height: 32)) }
        #expect(Double(ours) > Double(unsmoothed) * 1.1)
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
        #expect(reason(403, #"{"error":{"status":403,"message":"Forbidden"}}"#)
            .hasSuffix("(403): Forbidden"))
        #expect(reason(400, #"{"error":"invalid_grant","error_description":"Bad verifier"}"#)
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
        let model = PlaybackModel(preferences: MusicPlayerPreferencesModel())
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
        let model = PlaybackModel(preferences: MusicPlayerPreferencesModel())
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
            "menuBar.hideArtistWhenPaused", "menuBar.hideTitleWhenPaused", "menuBar.showArtist",
        ]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }

        let model = MenuBarPreferencesModel()
        #expect(!model.hideWhenNotPlaying)
        model.useLiveActivity = true
        #expect(model.hideWhenNotPlaying && model.hideArtistWhenPaused && model.hideTitleWhenPaused)
        #expect(MenuBarPreferencesModel().hideWhenNotPlaying)

        // It keeps its text while it goes away
        model.showArtist = true
        #expect(model.showsArtist(isPlaying: false))

        // A choice stays
        model.hideArtistWhenPaused = true
        model.useLiveActivity = false
        #expect(!model.hideWhenNotPlaying && model.hideArtistWhenPaused)
        #expect(!model.showsArtist(isPlaying: false) && model.showsArtist(isPlaying: true))
        #expect(!MenuBarPreferencesModel().hideWhenNotPlaying)
    }
}
