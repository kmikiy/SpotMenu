import AppKit
import SwiftUI

struct PlaybackView: View {
    @ObservedObject var model: PlaybackModel
    @ObservedObject var preferences: PlaybackAppearancePreferencesModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    /// For a picture of one design, with its controls always visible.
    var fixedDesign: PlaybackAppearancePreferencesModel.Design?
    @State private var isHovering = false
    @State private var isVolumeOpen = false
    @GestureState(resetTransaction: Transaction(animation: snap)) private var panelDrag: CGFloat = 0
    private static let snap = Animation.spring(response: 0.35, dampingFraction: 0.8)
    @Environment(\.colorScheme) private var systemColorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .frame(width: 300, height: 300)

            content
                .clipShape(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
        }
        .frame(width: 300, height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.2)) {
                isHovering = hovering
                if !hovering { isVolumeOpen = false }
            }
        }
    }

    private var showsControls: Bool { isHovering || fixedDesign != nil }

    @ViewBuilder
    private var content: some View {
        if #available(macOS 26, *), (fixedDesign ?? preferences.design) == .liquidGlass {
            glassContent
        } else {
            artwork(blurred: showsControls)

            if showsControls {
                controlsOverlay
            }
        }
    }

    private var panelOffset: CGFloat {
        min(max(preferences.panelPosition.offset + panelDrag, 0), 140)
    }

    @available(macOS 26, *)
    private var glassContent: some View {
        ZStack(alignment: .top) {
            artwork(blurred: false)

            if showsControls {
                // Softens the cover behind the glass, or the letters on it fight with ours
                artwork(blurred: false)
                    .blur(radius: 3, opaque: true)
                    .mask(alignment: .top) {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .frame(width: 280, height: 140)
                            .offset(y: panelOffset + 10)
                    }
                    .transition(.opacity)

                GlassPlayerPanel(
                    model: model,
                    preferences: preferences,
                    musicPlayerPreferencesModel: musicPlayerPreferencesModel
                )
                .contentShape(Rectangle())
                .padding(10)
                .offset(y: panelOffset)
                .gesture(
                    // Global, because the panel moves along
                    DragGesture(minimumDistance: 5, coordinateSpace: .global)
                        .updating($panelDrag) { drag, offset, _ in
                            offset = drag.translation.height
                        }
                        .onEnded { drag in
                            let end =
                                preferences.panelPosition.offset
                                + drag.predictedEndTranslation.height
                            withAnimation(Self.snap) {
                                preferences.panelPosition = .nearest(to: end)
                            }
                        }
                )
                .transition(.opacity)
            }
        }
        // The cover has no size until it is loaded
        .frame(width: 300, height: 300, alignment: .top)
    }

    @ViewBuilder
    private func artwork(blurred: Bool) -> some View {
        let blurRadius = blurred ? preferences.blurIntensity * 10 : 0
        let overlayColor =
            blurred
            ? adaptiveHoverTintColor.opacity(preferences.hoverTintOpacity)
            : nil

        if let url = model.imageURL {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: 300, height: 300)
                        .clipped()
                        .blur(radius: blurRadius)
                        .overlay(overlayColor)
                }
            }
        } else if let fallbackImage = model.image {
            fallbackImage
                .resizable()
                .scaledToFill()
                .frame(width: 300, height: 300)
                .clipped()
                .blur(radius: blurRadius)
                .overlay(overlayColor)
        } else {
            ZStack {
                Color.clear
                Image(systemName: "music.note")
                    .resizable()
                    .scaledToFit()
                    .foregroundColor(
                        preferences.foregroundColor.color.opacity(0.2)
                    )
                    .frame(width: 100, height: 100)
            }
            .frame(width: 300, height: 300)
            .blur(radius: blurRadius)
            .overlay(overlayColor)
        }
    }

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: model.openMusicApp) {
                    Image(model.playerIconName)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundColor(preferences.foregroundColor.color)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: {
                    NSApp.sendAction(
                        #selector(AppDelegate.preferencesAction),
                        to: nil,
                        from: nil
                    )
                }) {
                    Image(systemName: "gearshape.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundColor(preferences.foregroundColor.color)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
            .padding([.top, .leading, .trailing], 16)
            .padding(.bottom, 24)

            VStack(spacing: 12) {
                label(musicPlayerPreferencesModel.showTitleFirst ? model.title : model.artist)

                TransportButtons(
                    model: model, skipSize: 20, playSize: 40, area: 72, spacing: 33
                )
                .frame(width: 300, height: 100)
                .foregroundColor(preferences.foregroundColor.color)

                label(musicPlayerPreferencesModel.showTitleFirst ? model.artist : model.title)
            }

            Spacer(minLength: 0)

            HStack(alignment: .center) {

                if preferences.showVolumeControl, model.volume != nil {
                    VolumeControl(
                        volume: Binding(
                            get: { model.volume ?? 0 },
                            set: { model.setVolume($0) }
                        ),
                        color: preferences.foregroundColor.color,
                        barWidth: 92,
                        isOpen: $isVolumeOpen,
                        onToggleMute: model.toggleMute
                    )
                }

                Group {
                    Text(
                        formatTime(
                            model.currentTime,
                            styleMatching: model.totalTime
                        )
                    )
                    .font(.body.monospacedDigit())
                    .foregroundColor(preferences.foregroundColor.color)
                    .frame(alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)

                    CustomSlider(
                        value: Binding(
                            get: { model.currentTime },
                            set: { model.updatePlaybackPosition(to: $0) }
                        ),
                        range: 0...model.totalTime,
                        foregroundColor: preferences.foregroundColor.color,
                        trackColor: preferences.foregroundColor.color
                    )
                    .frame(maxWidth: .infinity)

                    Text(
                        formatTime(model.totalTime, styleMatching: model.totalTime)
                    )
                    .font(.body.monospacedDigit())
                    .foregroundColor(preferences.foregroundColor.color)
                    .frame(alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)

                    if model.isLikingImplemented
                        && musicPlayerPreferencesModel.likingEnabled
                    {
                        Button(action: model.toggleLiked) {
                            Image(systemName: model.isLiked == true ? "heart.fill" : "heart")
                                .resizable()
                                .scaledToFit()
                                .foregroundColor(preferences.foregroundColor.color)
                                .frame(width: 20, height: 20)
                                .opacity(model.isLiked == nil && !model.isLikePending ? 0.3 : 1)
                        }
                        .buttonStyle(.plain)
                        .help(
                            model.isLiked == nil
                                ? "Login to enable liking tracks" : "Toggle like status"
                        )
                    }
                }
                .opacity(isVolumeOpen ? 0 : 1)
            }
            .padding(.horizontal)
            .padding(.bottom, 16)

        }
        .padding(.horizontal)
        .transition(.opacity)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .foregroundColor(preferences.foregroundColor.color)
            .scrolling(
                text, font: .preferredFont(forTextStyle: .title3),
                color: NSColor(preferences.foregroundColor.color), isOn: preferences.scrollLongText)
            .lineLimit(preferences.scrollLongText ? 1 : 2)
            .padding(.horizontal)
    }

    private var adaptiveHoverTintColor: Color {
        return Color(preferences.hoverTintColor)
    }
}

func formatTime(_ seconds: Double, styleMatching total: Double) -> String {
    let s = Int(seconds)
    let t = Int(total)
    let (h, m, sec) = (s / 3600, (s % 3600) / 60, s % 60)
    let (th, tm) = (t / 3600, (t % 3600) / 60)

    if th > 0 {
        return String(format: "%d:%02d:%02d", h, m, sec)
    } else if tm >= 10 {
        return String(format: "%02d:%02d", m, sec)
    } else {
        return String(format: "%d:%02d", m, sec)
    }
}

#Preview {
    let model = PlaybackModel(preferences: MusicPlayerPreferencesModel())
    model.imageURL = URL(
        string:
            "https://i.scdn.co/image/ab67616d0000b27377054612c5275c1515b18a50"
    )
    model.artist = "The Weeknd"
    return PlaybackView(
        model: model,
        preferences: PlaybackAppearancePreferencesModel(),
        musicPlayerPreferencesModel: MusicPlayerPreferencesModel()
    )
}

/// Previous, play or pause, and next. They move like the ones in the Live Activity.
struct TransportButtons: View {
    @ObservedObject var model: PlaybackModel
    let skipSize: CGFloat
    let playSize: CGFloat
    let area: CGFloat
    let spacing: CGFloat
    var onlyNext = false

    var body: some View {
        HStack(spacing: spacing) {
            Button(action: model.skipBack) {}
                .buttonStyle(SkipStyle(isForward: false, size: skipSize, area: area))
                .accessibilityLabel("Previous Track")
                .opacity(onlyNext ? 0 : 1)
            Button(action: model.togglePlayPause) {}
                .buttonStyle(
                    PlayPauseStyle(isPlaying: model.isPlaying, size: playSize, area: area)
                )
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                .opacity(onlyNext ? 0 : 1)
            Button(action: model.skipForward) {}
                .buttonStyle(SkipStyle(isForward: true, size: skipSize, area: area))
                .accessibilityLabel("Next Track")
        }
    }
}

/// The old symbol shrinks away while the new one grows.
private struct PlayPauseStyle: ButtonStyle {
    let isPlaying: Bool
    let size: CGFloat
    let area: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            symbol("pause.fill", isShown: isPlaying)
            symbol("play.fill", isShown: !isPlaying)
        }
        .frame(width: area, height: area)
        .pressCircle(configuration.isPressed)
    }

    private func symbol(_ name: String, isShown: Bool) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .scaleEffect(isShown ? 1 : 0.01)
            .opacity(isShown ? 1 : 0)
            .animation(
                isShown ? .easeInOut(duration: 0.3) : .easeIn(duration: 0.1), value: isShown)
    }
}
