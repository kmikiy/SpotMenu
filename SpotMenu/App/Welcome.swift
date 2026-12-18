import SwiftUI

/// The first launch with the defaults of 2.4.0.
enum Welcome {
    case newUser, update

    /// Call this before the preferences are read. Returns nil if it was called before.
    static func prepare(
        _ defaults: UserDefaults = .standard, isUpdate: Bool = wasLaunchedBefore
    ) -> Welcome? {
        guard !defaults.bool(forKey: "welcome.isDone") else { return nil }
        defaults.set(true, forKey: "welcome.isDone")
        guard isUpdate else { return .newUser }

        // Whoever knows the old defaults keeps them
        let old: [String: Any] = [
            "playback.design": PlaybackAppearancePreferencesModel.Design.original.rawValue,
            "playback.showVolumeControl": false,
            "musicPlayer.showTitleFirst": false,
        ]
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        return .update
    }

    /// macOS creates our sandbox folder at the first launch. The settings can't tell: they are
    /// empty until something is changed.
    static var wasLaunchedBefore: Bool {
        let folder = try? FileManager.default.attributesOfItem(atPath: NSHomeDirectory())
        guard let created = folder?[.creationDate] as? Date else { return true }
        return created.timeIntervalSinceNow < -60
    }

    @MainActor private static var window: NSWindow?

    @MainActor
    func show(
        _ menuBarPreferencesModel: MenuBarPreferencesModel,
        _ preferences: PlaybackAppearancePreferencesModel,
        _ musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    ) {
        let view = WelcomeView(
            isUpdate: self == .update,
            menuBarPreferencesModel: menuBarPreferencesModel,
            preferences: preferences,
            musicPlayerPreferencesModel: musicPlayerPreferencesModel,
            example: PlaybackModel(
                example: .exampleCover, preferences: musicPlayerPreferencesModel),
            close: {
                Self.window?.close()
                Self.window = nil
            })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Welcome to SpotMenu"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        // We may lose the focus: Sparkle quits right after restarting us, and so may the click on
        // Live Activity, which hides the menu bar item
        window.level = .floating
        window.center()
        Self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
