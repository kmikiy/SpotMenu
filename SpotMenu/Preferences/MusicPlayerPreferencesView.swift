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
                    "\"Automatic\" picks the player that's running or installed, preferring Spotify."
                )
            }

            if MediaKeys.canPin {
                Section {
                    Toggle("Always Control the Music Player", isOn: $model.overridesMediaKeys)
                } header: {
                    Text("Media Keys")
                } footer: {
                    Text("Previous, play/pause and next go to your player, even while a browser plays.")
                }
            }

            if playbackModel.isLikingImplemented {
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

#Preview {
    MusicPlayerPreferencesView(
        model: MusicPlayerPreferencesModel(),
        playbackModel: PlaybackModel(preferences: MusicPlayerPreferencesModel())
    )
}
