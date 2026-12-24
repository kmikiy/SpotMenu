import SwiftUI

struct MusicPlayerPreferencesView: View {
    @ObservedObject var model: MusicPlayerPreferencesModel
    @ObservedObject var playbackModel: PlaybackModel
    @ObservedObject var spotifyAuthManager = SpotifyAuthManager.shared

    @State private var isTestingSpotifyConnection = false
    @State private var spotifyConnectionTestResult: Bool?
    @State private var showSpotifyConnectionTestResult = false
    @State private var isSpotifyAuthenticated = false
    @State private var isChoosingFolder = false

    var body: some View {
        Form {
            Section {
                Picker("Preferred Player", selection: $model.preferredMusicApp) {
                    ForEach(PreferredPlayer.allCases) { player in
                        Text(player.displayName).tag(player)
                    }
                }
            } footer: {
                Text(
                    "\"Automatic\" selects a running player first, then an installed player. Priority is Spotifast, Spotify, Apple Music, then Cider."
                )
            }

            if model.preferredMusicApp == .automatic || model.preferredMusicApp == .spotifast {
                SpotifastPreferencesSection(spotifast: playbackModel.spotifast,
                                            isActive: playbackModel.playerType == .spotifast)
            }

            if model.preferredMusicApp == .automatic || model.preferredMusicApp == .cider {
                CiderPreferencesSection(model: model, cider: playbackModel.cider,
                                        isActive: playbackModel.playerType == .cider)
            }

            if model.preferredMusicApp == .automatic || model.preferredMusicApp == .spotify {
                Section {
                    Toggle("Enable Track Liking", isOn: $model.likingEnabled)
                        .onChange(of: model.likingEnabled) { newValue in
                            if newValue && !isSpotifyAuthenticated {
                                LoginWindowManager.showLoginWindow(with: model)
                            }
                        }

                    if model.likingEnabled {
                        TextField(
                            "Spotify Client ID",
                            text: Binding(
                                get: { model.spotifyClientID ?? "" },
                                set: { newValue in
                                    let trimmed = newValue.trimmingCharacters(
                                        in: .whitespacesAndNewlines
                                    )
                                    model.spotifyClientID = trimmed.isEmpty ? nil : trimmed
                                }
                            ),
                            prompt: Text("Enter Spotify Client ID")
                        )

                        HStack {
                            if showSpotifyConnectionTestResult {
                                HStack(spacing: 6) {
                                    if isTestingSpotifyConnection {
                                        ProgressView()
                                            .scaleEffect(0.5)
                                        Text("Testing")
                                    } else {
                                        Image(systemName: connectionStatusIcon)
                                        Text(connectionStatusText)
                                    }
                                }
                                .foregroundColor(connectionStatusColor)
                                .font(.caption)
                            }

                            Spacer()

                            Button("Test Connection") {
                                testConnection()
                            }
                            .disabled(isTestingSpotifyConnection)

                            if !isSpotifyAuthenticated {
                                Button("Log In to Spotify") {
                                    LoginWindowManager.showLoginWindow(with: model)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Spotify Liking")
                } footer: {
                    Text(
                        "Liking needs a Spotify Client ID. You can create one at developer.spotify.com."
                    )
                }
            }

            if playbackModel.playerType == .spotify {
                Section {
                    LabeledContent("Custom Folder") {
                        Text(model.localFilesFolder?.lastPathComponent ?? "None")
                            .help(model.localFilesFolder?.path ?? "")
                        if model.localFilesFolder != nil {
                            Button("Remove") { model.localFilesFolder = nil }
                        }
                        Button("Choose…") { isChoosingFolder = true }
                    }
                } header: {
                    Text("Album Art for Local Files")
                } footer: {
                    Text(
                        "Spotify doesn't share the album art of local files. SpotMenu reads it from the files in Downloads, Music and the folder you choose."
                    )
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 600)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if let folder = try? result.get() { model.localFilesFolder = folder }
        }
        .onAppear {
            SpotifyAuthManager.shared.checkAuthenticationStatus { isAuthed in
                DispatchQueue.main.async {
                    isSpotifyAuthenticated = isAuthed
                    spotifyConnectionTestResult = isAuthed
                    showSpotifyConnectionTestResult = true
                }
            }
        }
        .onChange(of: model.spotifyClientID) { _ in
            isSpotifyAuthenticated = false
            showSpotifyConnectionTestResult = false
        }
        .onChange(of: spotifyAuthManager.didAuthenticate) { newValue in
            if newValue {
                isSpotifyAuthenticated = true
                spotifyConnectionTestResult = true
                showSpotifyConnectionTestResult = true
            }
        }
    }

    private func testConnection() {
        isTestingSpotifyConnection = true
        spotifyConnectionTestResult = nil
        showSpotifyConnectionTestResult = true
        let start = Date()

        // Any song will do: this asks Spotify what liking has to ask.
        SpotifyAuthManager.shared.checkIfTrackIsLiked(
            trackID: "7a3LWj5xSFhFRYmztS8wgK"
        ) { isLiked in
            let elapsed = Date().timeIntervalSince(start)
            let delay = max(0.5 - elapsed, 0)

            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let isAuthed = isLiked != nil
                self.spotifyConnectionTestResult = isAuthed
                self.isSpotifyAuthenticated = isAuthed
                self.isTestingSpotifyConnection = false
            }
        }
    }

    private var connectionStatusText: String {
        if isTestingSpotifyConnection {
            return "Testing"
        } else if let result = spotifyConnectionTestResult {
            return result ? "Connected" : "Not Connected"
        } else {
            return "Unknown"
        }
    }

    private var connectionStatusIcon: String {
        if isTestingSpotifyConnection {
            return "hourglass"
        } else if let result = spotifyConnectionTestResult {
            return result ? "checkmark.circle.fill" : "xmark.circle.fill"
        } else {
            return "questionmark.circle"
        }
    }

    private var connectionStatusColor: Color {
        if isTestingSpotifyConnection {
            return .gray
        }
        if let result = spotifyConnectionTestResult {
            return result ? .green : .red
        } else {
            return .gray
        }
    }
}

private struct SpotifastPreferencesSection: View {
    @ObservedObject var spotifast: SpotifastSession
    let isActive: Bool

    var body: some View {
        Section("Spotifast") {
            Text("Keep Spotifast 0.17.1 or later open. Playback and liking use your existing Spotifast sign-in.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if isActive, let message = spotifast.statusMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Open Spotifast") { openApp(bundleIdentifier: "rocks.spotifast.Spotifast") }
                if isActive { Button("Retry Connection") { spotifast.refresh() } }
            }
        }
    }
}

private struct CiderPreferencesSection: View {
    @ObservedObject var model: MusicPlayerPreferencesModel
    @ObservedObject var cider: CiderSession
    let isActive: Bool
    @State private var showManualToken = false
    @State private var manualToken = ""

    var body: some View {
        Section("Cider Integration") {
            TextField("Host", text: $model.ciderHost)
                .help("Loopback only: 127.0.0.1, localhost, or ::1")
            TextField("Port", value: $model.ciderPort, format: .number.grouping(.never))
            if isActive {
                Text(cider.connection.message).foregroundStyle(.secondary)
                if cider.connection == .connected {
                    switch cider.liveUpdates {
                    case .checking:
                        Text("Waiting for playback events to confirm WebSockets API")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    case .active:
                        Label("WebSocket playback updates active", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .unavailable:
                        EmptyView()
                    }
                }
            } else {
                Text("Select Cider as the preferred player to check its connection.")
                    .foregroundStyle(.secondary)
            }
            if isActive && cider.connection == .connected && cider.liveUpdates == .unavailable {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Live playback updates are unavailable", systemImage: "exclamationmark.triangle")
                    Text(
                        "In Cider, open Settings → Connections → External Applications " +
                        "and enable WebSockets API. SpotMenu checks playback about every " +
                        "two seconds until live updates return."
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Open Cider") { openApp(bundleIdentifier: "sh.cider.genten.mac") }
                        Button("Check Again") { cider.reconnect() }
                    }
                }
            }
            if isActive && cider.libraryAuthorizationRequired {
                Text("Approve SpotMenu again in Cider to enable favorites. The new request adds library access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isActive, let version = cider.rpcVersion {
                Text("RPC version \(version)").font(.caption).foregroundStyle(.secondary)
            }
            if let message = cider.statusMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button(isActive && cider.connection == .connected ? "Reauthorize in Cider" : "Authorize in Cider") {
                    cider.authorize()
                }
                    .help("SpotMenu stores Cider's playback and library token in macOS Keychain.")
                    .disabled(cider.authorizationBusy)
                if cider.authorizationBusy { ProgressView().controlSize(.small) }
                if isActive { Button("Retry Connection") { cider.reconnect() } }
            }
            DisclosureGroup("Enter token manually", isExpanded: $showManualToken) {
                SecureField("Cider RPC token", text: $manualToken)
                Button("Save Token") {
                    cider.saveManualToken(manualToken)
                    manualToken = ""
                }
                .disabled(manualToken.isEmpty)
            }
        }
    }
}

#Preview {
    MusicPlayerPreferencesView(
        model: MusicPlayerPreferencesModel(),
        playbackModel: PlaybackModel(preferences: MusicPlayerPreferencesModel())
    )
}
