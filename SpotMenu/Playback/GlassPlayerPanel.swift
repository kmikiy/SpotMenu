import SwiftUI

/// The "Liquid Glass" design: the song and all controls on one panel of glass.
@available(macOS 26, *)
struct GlassPlayerPanel: View {

    @ObservedObject var model: PlaybackModel
    @ObservedObject var preferences: PlaybackAppearancePreferencesModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel

    @State private var isVolumeOpen = false

    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    /// Keeps the text readable. Apple suggests 35%, which is the middle of the Liquid Glass
    /// slider in System Settings.
    // ponytail: undocumented key, 35% for everyone if macOS renames it
    private var dimming: Double {
        let amount = UserDefaults.standard.object(forKey: "NSGlassTintAmount") as? Double ?? 0.5
        return 0.2 + 0.3 * min(max(amount, 0), 1)
    }

    private var color: Color { preferences.foregroundColor.color }

    var body: some View {
        VStack(spacing: 6) {
            header
            progress
            buttons
        }
        .foregroundColor(color)
        .padding(.horizontal, 16)
        .frame(height: 140)
        .glassEffect(.clear, in: shape)
        .background(shape.fill(preferences.foregroundColor == .white ? .black : .white).opacity(dimming))
        .environment(\.colorScheme, preferences.foregroundColor == .white ? .dark : .light)
    }

    private var header: some View {
        let titleFirst = musicPlayerPreferencesModel.showTitleFirst
        let top = titleFirst ? model.title : model.artist
        let bottom = titleFirst ? model.artist : model.title
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(top).font(.headline)
                    .scrolling(
                        top, font: .preferredFont(forTextStyle: .headline), color: NSColor(color),
                        isOn: preferences.scrollLongText)
                Text(bottom).font(.subheadline)
                    .scrolling(
                        bottom, font: .preferredFont(forTextStyle: .subheadline),
                        color: NSColor(color), isOn: preferences.scrollLongText)
                    .opacity(0.85)
            }
            .lineLimit(1)
            .help("\(top)\n\(bottom)")

            Spacer(minLength: 0)

            iconButton(Image(model.playerIconName).renderingMode(.template), size: 17) {
                model.openMusicApp()
            }
            iconButton(Image(systemName: "gearshape.fill"), size: 17) {
                NSApp.sendAction(#selector(AppDelegate.preferencesAction), to: nil, from: nil)
            }
        }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            Text(formatTime(model.currentTime, styleMatching: model.totalTime)).fixedSize()
            BarSlider(
                value: Binding(
                    get: { model.currentTime },
                    set: { model.updatePlaybackPosition(to: $0) }
                ),
                range: 0...model.totalTime,
                color: color
            )
            Text(formatTime(model.totalTime, styleMatching: model.totalTime)).fixedSize()
        }
        .font(.caption.monospacedDigit())
    }

    private var buttons: some View {
        ZStack {
            TransportButtons(
                model: model, skipSize: 17, playSize: 28, area: 44, spacing: 12,
                // The volume bar covers the others
                onlyNext: isVolumeOpen)
            HStack {
                if preferences.showVolumeControl, model.volume != nil {
                    VolumeControl(
                        volume: Binding(
                            get: { model.volume ?? 0 }, set: { model.setVolume($0) }),
                        color: color, barWidth: 110, isGlass: true, isOpen: $isVolumeOpen,
                        onToggleMute: model.toggleMute
                    )
                }
                Spacer()
                if model.isLikingImplemented, musicPlayerPreferencesModel.likingEnabled {
                    heart
                }
            }
        }
        .frame(height: 44)
    }

    private var heart: some View {
        iconButton(
            Image(systemName: model.isLiked == true ? "heart.fill" : "heart"), size: 18
        ) {
            model.toggleLiked()
        }
        .opacity(model.isLiked == nil && !model.isLikePending ? 0.3 : 1)
        .help(model.isLiked == nil ? "Login to enable liking tracks" : "Toggle like status")
    }

    private func iconButton(
        _ image: Image, size: CGFloat, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
