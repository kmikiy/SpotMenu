import Combine
import KeyboardShortcuts
import SwiftUI

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    /// Stays above the preferences models, which read what this prepares.
    private let welcome = Welcome.prepare()
    var statusItem: NSStatusItem!
    var statusItemModel = StatusItemModel()
    var playbackAppearancePreferencesModel =
        PlaybackAppearancePreferencesModel()
    var musicPlayerPreferencesModel = MusicPlayerPreferencesModel()
    var playbackModel: PlaybackModel!
    var menuBarPreferencesModel = MenuBarPreferencesModel()
    var popoverManager: PopoverManager!
    var preferencesWindow: NSWindow?
    var eventMonitor: Any?
    var menuBarPreferencesModelCancellable: AnyCancellable?
    private var musicPlayerPreferencesModelCancellable: AnyCancellable?
    private var mediaKeysCancellable: AnyCancellable?
    private var likeShortcutsCancellable: AnyCancellable?
    var isUsingCustomStatusView = false
    let liveActivityArtwork = LiveActivityArtwork()
    private let liveActivityScrubber = LiveActivityScrubber()
    private var scroll = (text: "", step: 0, steps: 0)
    private var scrolling: Task<Void, Error>?
    private var nextUpdate: Timer?
    private var resignedAt = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        playbackModel = PlaybackModel(preferences: musicPlayerPreferencesModel)

        // Configure status item and button
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )

        // Handle right-click menu
        NSEvent.addLocalMonitorForEvents(matching: [.rightMouseUp]) {
            [weak self] event in
            self?.handleRightClick(event: event)
            return nil
        }

        // Observe playback updates
        NotificationCenter.default.addObserver(
            forName: .contentModelDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }

        // Buttons in the Live Activity
        NotificationCenter.default.addObserver(
            forName: .playbackCommand,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let command = notification.object as? String else { return }
            MainActor.assumeIsolated {
                let command = PlaybackCommand(rawValue: command)
                // Proves to the scrubber that the open card is ours
                self?.liveActivityScrubber.cardClicked()
                // The next song would have to wait until macOS has drawn a scroll step
                if command == .previous || command == .next { self?.scrolling?.cancel() }
                switch command {
                case .previous: self?.playbackModel.skipBack()
                case .playPause: self?.playbackModel.togglePlayPause()
                case .next: self?.playbackModel.skipForward()
                case .toggleLike: self?.playbackModel.toggleLiked()
                case .ignore, nil: break
                }
            }
        }

        // Set up popover manager
        let playbackView = PlaybackView(
            model: playbackModel,
            preferences: playbackAppearancePreferencesModel,
            musicPlayerPreferencesModel: musicPlayerPreferencesModel
        )
        popoverManager = PopoverManager(contentView: playbackView)
        popoverManager.onChange = { [weak self] isShown in
            self?.playbackModel.isWatched = isShown
            self?.updateStatusItem()
        }

        // Global event monitor to dismiss popover
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown,
        ]) { [weak self] _ in
            self?.popoverManager.dismiss()
            self?.scrubLiveActivity()
            self?.liveActivityMayOpen()
        }

        StatusItemConfigurator.configure(
            statusItem: statusItem,
            statusItemModel: statusItemModel,
            menuBarPreferencesModel: menuBarPreferencesModel,
            musicPlayerPreferencesModel: musicPlayerPreferencesModel,
            playBackModel: playbackModel,
            toggleAction: #selector(togglePopover),
            target: self
        )

        setupKeyboardShortcuts()
        // Or they keep their keys from other apps while the settings don't even show them
        likeShortcutsCancellable = musicPlayerPreferencesModel.$likingEnabled
            .combineLatest(playbackModel.$playerType)
            .map { isOn, player in isOn && player == .spotify }
            .removeDuplicates()
            .sink { canLike in
                let names: [KeyboardShortcuts.Name] = [.toggleLike, .likeTrack, .unlikeTrack]
                if canLike { KeyboardShortcuts.enable(names) } else { KeyboardShortcuts.disable(names) }
            }
        mediaKeysCancellable = musicPlayerPreferencesModel.$overridesMediaKeys
            .combineLatest(playbackModel.$playerType)
            .map { isOn, player in isOn ? player.bundleIdentifier : nil }
            .removeDuplicates()
            .sink { app in MainActor.assumeIsolated { MediaKeys.pin(to: app) } }
        updateStatusItem()

        // Later, because both announce a change before they make it
        menuBarPreferencesModelCancellable = menuBarPreferencesModel.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
        musicPlayerPreferencesModelCancellable = musicPlayerPreferencesModel.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.playbackModel.fetchInfo() }

        // Not during the tests: nobody could answer
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            // Starts checking for updates
            _ = UpdaterManager.shared
            welcome?.show(
                menuBarPreferencesModel, playbackAppearancePreferencesModel,
                musicPlayerPreferencesModel)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        // A click in the Live Activity can start the app and arrive before it's ready
        guard playbackModel != nil else {
            DispatchQueue.main.async { self.application(application, open: urls) }
            return
        }
        // Clicks in the Live Activity
        if url.host == "player" || (url.host == "card" && liveActivityScrubber.clickedSong) {
            return playbackModel.openMusicApp()
        }
        if url.host == "card" { return }
        if url.host == "settings" { return preferencesAction() }
        SpotifyAuthManager.shared.handleRedirect(url: url)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows: Bool
    ) -> Bool {
        // There may be nothing in the menu bar to click, so this is the way in.
        if #available(macOS 27.3, *) { LiveActivityManager.shared.showAgain() }
        preferencesAction()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MediaKeys.pin(to: nil)
        if #available(macOS 27.3, *) {
            LiveActivityManager.shared.endBeforeQuit()
        }
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func setupKeyboardShortcuts() {
        KeyboardShortcuts.onKeyUp(for: .playPause) { [weak self] in
            self?.playbackModel.togglePlayPause()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .nextTrack) { [weak self] in
            self?.playbackModel.skipForward()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .previousTrack) { [weak self] in
            self?.playbackModel.skipBack()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .toggleLike) { [weak self] in
            self?.playbackModel.toggleLiked()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .likeTrack) { [weak self] in
            self?.playbackModel.likeTrack()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .unlikeTrack) { [weak self] in
            self?.playbackModel.unlikeTrack()
            // Immediately update status item for keyboard shortcut feedback
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }
    }

    /// Moves long text around once, waits, and starts over. Each step is an update
    /// that the system animates; moving without a break would keep the CPU busy.
    private func scrollLongText() {
        let (title, artist) = (playbackModel.title, playbackModel.artist)
        let text = playbackModel.isPlaying ? "\(title)|\(artist)" : ""
        let titleFirst = musicPlayerPreferencesModel.showTitleFirst
        // Each step is an update for macOS to draw, so none for a closed card
        let isOn = menuBarPreferencesModel.useLiveActivity
        let steps = LiveActivityLine.scrollSteps(
            pill: isOn && menuBarPreferencesModel.scrollLongText
                ? LiveActivityLine.order(
                    title: menuBarPreferencesModel.showTitle ? title : "",
                    artist: menuBarPreferencesModel.showArtist ? artist : "",
                    titleFirst: titleFirst) : [],
            card: isOn && menuBarPreferencesModel.scrollLongCardText
                && LiveActivityScrubber.cardWindow() != nil
                ? LiveActivityLine.order(title: title, artist: artist, titleFirst: titleFirst) : [])
        guard text != scroll.text || steps != scroll.steps else { return }

        scroll = (text, 0, steps)
        scrolling?.cancel()
        guard !text.isEmpty, steps > 0 else { return }
        scrolling = Task { [weak self] in
            try await Task.sleep(for: .seconds(3))
            while true {
                for step in 1...steps {
                    // The open card hides the pill, and updates would hold up its buttons.
                    while self?.menuBarPreferencesModel.scrollLongCardText == false,
                        LiveActivityScrubber.cardWindow() != nil
                    {
                        try await Task.sleep(for: .seconds(1))
                    }
                    self?.scroll.step = step
                    self?.syncLiveActivity()
                    // Just before the 2 seconds are over, so that it doesn't stop.
                    try await Task.sleep(for: .seconds(1.9))
                }
                try await Task.sleep(for: .seconds(1))
                self?.scroll.step = 0
                self?.syncLiveActivity()
                try await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func scrubLiveActivity() {
        guard menuBarPreferencesModel.useLiveActivity else { return }
        liveActivityScrubber.mouseDown(canSeek: playbackModel.totalTime > 1) {
            [weak self] fraction in
            guard let self else { return }
            playbackModel.updatePlaybackPosition(to: fraction * playbackModel.totalTime)
            updateStatusItem()
        }
    }

    /// The song may have been moved in the player since the last fetch.
    private func liveActivityMayOpen() {
        guard menuBarPreferencesModel.useLiveActivity,
            let screen = NSScreen.screens.first(where: {
                NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
            }), NSEvent.mouseLocation.y > screen.frame.maxY - 50
        else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard LiveActivityScrubber.cardWindow() != nil else { return }
            self.playbackModel.fetchInfo()
        }
    }

    /// Only while something changes without anyone telling us: what an open card or popover
    /// holds back has to follow when it closes.
    private func scheduleNextUpdate() {
        nextUpdate?.invalidate()
        nextUpdate = nil
        guard
            popoverManager.isShown
                || (menuBarPreferencesModel.useLiveActivity
                    && LiveActivityScrubber.cardWindow() != nil)
        else { return }
        nextUpdate = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
        nextUpdate?.tolerance = 0.2
    }

    private func syncLiveActivity() {
        guard #available(macOS 27.3, *) else { return }

        let enabled = menuBarPreferencesModel.useLiveActivity
        let manager = LiveActivityManager.shared
        let artwork = enabled ? liveActivityArtwork.artwork(for: playbackModel) : nil
        if enabled && liveActivityArtwork.isLoading { return }
        scrollLongText()

        let isPlaying = playbackModel.isPlaying
        let showsTitle = menuBarPreferencesModel.showsTitle(isPlaying: isPlaying)
        let showsArtist =
            menuBarPreferencesModel.showsArtist(isPlaying: isPlaying)
            && !playbackModel.artist.isEmpty
        let showsWaveform = menuBarPreferencesModel.showLiveActivityWaveform
        let scrollsText = menuBarPreferencesModel.scrollLongText
        manager.sync(
            enabled && !playbackModel.title.isEmpty
                ? NowPlayingState(
                    title: playbackModel.title,
                    artist: playbackModel.artist,
                    isPlaying: playbackModel.isPlaying,
                    duration: playbackModel.totalTime,
                    elapsed: playbackModel.currentTime,
                    date: playbackModel.currentTimeDate,
                    artwork: artwork,
                    pill: PillLayout(
                        showsTitle: showsTitle,
                        showsArtist: showsArtist,
                        // Something has to be there to click
                        showsArtwork: menuBarPreferencesModel.showLiveActivityArtwork
                            || !(showsTitle || showsArtist || showsWaveform),
                        showsWaveform: showsWaveform,
                        textWidth: LiveActivityLine.pillWidth(
                            LiveActivityLine.order(
                                title: showsTitle ? playbackModel.title : "",
                                artist: showsArtist ? playbackModel.artist : "",
                                titleFirst: musicPlayerPreferencesModel.showTitleFirst),
                            scrolls: scrollsText)),
                    showsTitleFirst: musicPlayerPreferencesModel.showTitleFirst,
                    animatesWaveform: menuBarPreferencesModel.animateWaveform,
                    animatesCardWaveform: menuBarPreferencesModel.animateCardWaveform,
                    canLike: playbackModel.isLikingImplemented
                        && musicPlayerPreferencesModel.likingEnabled,
                    isLiked: playbackModel.isLiked == true,
                    scrollsText: scrollsText,
                    scrollsCardText: menuBarPreferencesModel.scrollLongCardText,
                    scrollStep: scroll.step,
                    scrollSteps: scroll.steps
                ) : nil,
            hidesWhenPaused: menuBarPreferencesModel.hideWhenNotPlaying
        )
    }

    /// Hidden while the Live Activity stands in for it, or while nothing plays if
    /// the user chose that. Not under an open popover, where a pause can be undone.
    nonisolated static func showsStatusItem(
        usesLiveActivity: Bool, hidesWhenNotPlaying: Bool,
        isPlaying: Bool, isOpen: Bool
    ) -> Bool {
        !usesLiveActivity && (!hidesWhenNotPlaying || isPlaying || isOpen)
    }

    private func updateVisibility() {
        var usesLiveActivity = false
        if #available(macOS 27.3, *) {
            usesLiveActivity =
                menuBarPreferencesModel.useLiveActivity
                && !LiveActivityManager.shared.needsFallback
        }
        let show = Self.showsStatusItem(
            usesLiveActivity: usesLiveActivity,
            hidesWhenNotPlaying: menuBarPreferencesModel.hideWhenNotPlaying,
            isPlaying: playbackModel.isPlaying,
            isOpen: popoverManager.isShown)
        if statusItem.isVisible != show { statusItem.isVisible = show }
    }

    func updateStatusItem() {
        syncLiveActivity()
        updateVisibility()
        scheduleNextUpdate()
        // Or it shrinks to the icon while it disappears
        guard statusItem.isVisible else { return }

        // Update status item model first
        statusItemModel.artist = playbackModel.artist
        statusItemModel.title = playbackModel.title
        statusItemModel.isPlaying = playbackModel.isPlaying
        statusItemModel.isLiked = playbackModel.isLiked
        statusItemModel.playerIconName = playbackModel.playerIconName

        // Update width immediately and synchronously after model changes
        StatusItemConfigurator.updateWidth(
            statusItem: statusItem,
            maxWidth: menuBarPreferencesModel.maxStatusItemWidth
        )
        
        // Force immediate layout update to prevent truncation flash
        statusItem.button?.needsLayout = true
        statusItem.button?.layoutSubtreeIfNeeded()
        
        // Ensure the hosting view updates its layout immediately
        if let hostingView = statusItem.button?.subviews.compactMap({ $0 as? NSHostingView<StatusItemView> }).first {
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
        }
    }

    func applicationDidResignActive(_ notification: Notification) { resignedAt = Date() }

    @objc func togglePopover() {
        // A click on the item makes macOS go to the last app, whose windows cover the settings
        if preferencesWindow?.isVisible == true, -resignedAt.timeIntervalSinceNow < 1 {
            NSApp.activate(ignoringOtherApps: true)
        }
        popoverManager.toggle(relativeTo: statusItem.button)
    }

    private func handleRightClick(event: NSEvent) {
        guard let button = statusItem.button,
            button.frame.contains(
                button.convert(event.locationInWindow, from: nil)
            )
        else { return }

        popoverManager.dismiss()
        statusItem.menu = MenuBuilder.build(delegate: self)
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc func refreshAction() {
        playbackModel.fetchInfo()
    }

    @objc func preferencesAction() {
        if preferencesWindow == nil {
            let hostingController = NSHostingController(
                rootView: PreferencesView(
                    menuBarPreferencesModel: menuBarPreferencesModel,
                    playbackModel: playbackModel,
                    musicPlayerPreferencesModel: musicPlayerPreferencesModel,
                    playbackAppearancePreferencesModel:
                        playbackAppearancePreferencesModel
                )
            )

            let window = NSWindow(contentViewController: hostingController)
            window.title = "Settings"
            window.styleMask = [
                .titled, .closable, .miniaturizable, .resizable,
                .fullSizeContentView,
            ]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden

            // Configure toolbar for modern macOS look
            let toolbar = NSToolbar(identifier: "PreferencesToolbar")
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
            window.toolbarStyle = .unified

            // Set window size
            let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
            window.setContentSize(NSSize(width: 700, height: min(800, screenHeight)))
            window.minSize = NSSize(width: 600, height: 400)
            window.center()
            window.isReleasedWhenClosed = false
            window.level = .normal

            // Modern rounded corners
            window.backgroundColor = .clear
            window.isOpaque = false

            preferencesWindow = window
        }

        preferencesWindow?.makeKeyAndOrderFront(nil)
        preferencesWindow?.makeMain()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }

}

func nsImage<Content: View>(
    from view: Content,
    size: CGSize,
    scale: CGFloat = 1.0
) -> NSImage? {
    let hostingView = NSHostingView(rootView: view)
    hostingView.frame = CGRect(origin: .zero, size: size)

    let rep = hostingView.bitmapImageRepForCachingDisplay(
        in: hostingView.bounds
    )
    guard let imageRep = rep else { return nil }

    hostingView.cacheDisplay(in: hostingView.bounds, to: imageRep)

    let nsImage = NSImage(size: size)
    nsImage.addRepresentation(imageRep)

    return nsImage
}
