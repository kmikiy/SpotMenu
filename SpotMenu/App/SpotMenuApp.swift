import SwiftUI

@main
struct SpotMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // We handle windows manually through managers. Not a WindowGroup: that opens an
        // invisible window, which makes macOS switch desktops when the Live Activity is clicked
        Settings {
            EmptyView()
        }
        .commands {
            // Replace default Settings command with our custom implementation
            CommandGroup(replacing: .appSettings) {
                Button("Preferences...") {
                    appDelegate.preferencesAction()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
