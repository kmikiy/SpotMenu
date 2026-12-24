import KeyboardShortcuts
import SwiftUI

enum MediaAction: String, CaseIterable, Identifiable {
    case playPause = "Play / Pause"
    case nextTrack = "Next Track"
    case previousTrack = "Previous Track"

    var id: String { self.rawValue }
    var shortcutName: KeyboardShortcuts.Name {
        switch self {
        case .playPause: return .playPause
        case .nextTrack: return .nextTrack
        case .previousTrack: return .previousTrack
        }
    }
}

struct ShortcutPreferencesView: View {
    @ObservedObject var model: PlaybackModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel

    var body: some View {
        Form {
            Section("Playback") {
                ForEach(MediaAction.allCases) { action in
                    recorder(action.rawValue, action.shortcutName)
                }
            }

            if model.isLikingImplemented && (model.usesPlayerLiking || musicPlayerPreferencesModel.likingEnabled) {
                Section("Liking") {
                    recorder("Like Track", .likeTrack)
                    recorder("Unlike Track", .unlikeTrack)
                    recorder("Toggle Like", .toggleLike)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 600)
    }

    private func recorder(_ title: String, _ name: KeyboardShortcuts.Name) -> some View {
        LabeledContent(title) {
            KeyboardShortcuts.Recorder(for: name)
        }
    }
}

#Preview {
    ShortcutPreferencesView(
        model: PlaybackModel(preferences: MusicPlayerPreferencesModel()),
        musicPlayerPreferencesModel: MusicPlayerPreferencesModel()
    )
}
