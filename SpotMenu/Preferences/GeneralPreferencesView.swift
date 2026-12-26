import ServiceManagement
import Sparkle
import SwiftUI

struct GeneralPreferencesView: View {
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    @ObservedObject var playbackModel: PlaybackModel
    private var updater: SPUUpdater { UpdaterManager.shared.updater }
    @State private var automaticallyChecksForUpdates = false
    @State private var automaticallyDownloadsUpdates = false
    @State private var lastUpdateCheckDate: Date?

    var body: some View {
        Form {
            LoginItemSection()

            Section {
                Picker("Show First", selection: $musicPlayerPreferencesModel.showTitleFirst) {
                    Text("Artist").tag(false)
                    Text("Title").tag(true)
                }
                if playbackModel.playerType == .spotify {
                    Picker(
                        "Podcasts and Audiobooks",
                        selection: $musicPlayerPreferencesModel.longFormTitleStyle
                    ) {
                        ForEach(LongFormTitleStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                }
            } header: {
                Text("Artist and Title")
            } footer: {
                Text("In the menu bar, the popover and the Live Activity.")
            }

            Section {
                Toggle(
                    "Automatically Check for Updates",
                    isOn: Binding(
                        get: { automaticallyChecksForUpdates },
                        set: { newValue in
                            automaticallyChecksForUpdates = newValue
                            updater.automaticallyChecksForUpdates = newValue
                        }
                    )
                )
                Toggle(
                    "Automatically Download Updates",
                    isOn: Binding(
                        get: { automaticallyDownloadsUpdates },
                        set: { newValue in
                            automaticallyDownloadsUpdates = newValue
                            updater.automaticallyDownloadsUpdates = newValue
                        }
                    )
                )
                .disabled(!automaticallyChecksForUpdates)
                LabeledContent(
                    "Last Checked",
                    value: lastUpdateCheckDate?.formatted(
                        date: .abbreviated, time: .shortened) ?? "Never")
                Button("Check for Updates Now") {
                    updater.checkForUpdates()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        lastUpdateCheckDate = updater.lastUpdateCheckDate
                    }
                }
            } header: {
                Text("Software Updates")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 600)
        .onAppear {
            automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
            automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
            lastUpdateCheckDate = updater.lastUpdateCheckDate
        }
    }
}

/// The switch for "Open at Login", and what is wrong if macOS doesn't allow it.
struct LoginItemSection: View {
    @State private var opensAtLogin = false
    @State private var needsApproval = false
    @State private var loginItemError: String?

    var body: some View {
        Section {
            Toggle(
                "Open at Login",
                isOn: Binding(
                    get: { opensAtLogin },
                    set: { newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            loginItemError = nil
                        } catch {
                            // Otherwise the switch just flips back with no reason given.
                            loginItemError = error.localizedDescription
                        }
                        readLoginItem()
                    }
                )
            )
            .onAppear(perform: readLoginItem)
            // The user can change it in System Settings too.
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification)
            ) { _ in readLoginItem() }
            if needsApproval {
                Button("Open Login Items Settings") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        } header: {
            Text("Startup")
        } footer: {
            if let loginItemError {
                Text("macOS didn't allow it: \(loginItemError)")
                    .foregroundStyle(.red)
            } else if needsApproval {
                Text("Allow SpotMenu under Login Items in System Settings.")
            }
        }
    }

    private func readLoginItem() {
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}

#Preview {
    GeneralPreferencesView(
        musicPlayerPreferencesModel: MusicPlayerPreferencesModel(),
        playbackModel: PlaybackModel(preferences: MusicPlayerPreferencesModel()))
}
