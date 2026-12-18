import ServiceManagement
import Sparkle
import SwiftUI

struct GeneralPreferencesView: View {
    private var updater: SPUUpdater { UpdaterManager.shared.updater }
    @State private var opensAtLogin = false
    @State private var needsApproval = false
    @State private var loginItemError: String?
    @State private var automaticallyChecksForUpdates = false
    @State private var automaticallyDownloadsUpdates = false
    @State private var lastUpdateCheckDate: Date?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Form {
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
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)

                Form {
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
            }
            .scrollDisabled(true)
            .frame(maxWidth: 600)
            .padding(20)
        }
        .onAppear {
            readLoginItem()
            automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
            automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
            lastUpdateCheckDate = updater.lastUpdateCheckDate
        }
        // The user can change it in System Settings too.
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in readLoginItem() }
    }

    private func readLoginItem() {
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}

#Preview {
    GeneralPreferencesView()
}
