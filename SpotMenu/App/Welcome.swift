import AppKit
import ServiceManagement

/// What to ask at the first launch with the defaults of 2.4.0.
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

    @MainActor
    func ask(_ popover: PlaybackAppearancePreferencesModel) {
        switch self {
        case .newUser:
            guard SMAppService.mainApp.status != .enabled,
                confirm(Self.loginAlert)
            else { return }
            do {
                try SMAppService.mainApp.register()
            } catch {
                NSAlert(error: error).runModal()
            }
        case .update:
            guard !popover.usesLiquidGlass || !popover.showVolumeControl,
                confirm(Self.updateAlert)
            else { return }
            popover.design = .liquidGlass
            popover.showVolumeControl = true
        }
    }

    @MainActor
    private func confirm(_ alert: NSAlert) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    @MainActor
    static var loginAlert: NSAlert {
        alert(
            "Open SpotMenu at Login?",
            "You can change this at any time in Settings > General.",
            buttons: ["Open at Login", "Not Now"])
    }

    @MainActor
    static var updateAlert: NSAlert {
        if #available(macOS 26, *) {
            return alert(
                "SpotMenu Has a New Look",
                "The popover now comes in Liquid Glass and with a volume control. You can change both at any time in Settings > Popover.",
                buttons: ["Switch to the New Look", "Keep It as It Is"])
        }
        return alert(
            "SpotMenu Has a Volume Control",
            "Do you want to show it in the popover? You can change this at any time in Settings > Popover.",
            buttons: ["Show Volume Control", "Not Now"])
    }

    @MainActor
    private static func alert(_ title: String, _ text: String, buttons: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }
}
