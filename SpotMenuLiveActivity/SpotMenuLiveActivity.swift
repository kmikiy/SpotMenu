import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct SpotMenuLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowPlayingAttributes.self) { context in
            // Opens when the menu bar item is clicked.
            PlayerCard(state: context.state)
                .padding([.horizontal, .top], 20)
                .padding(.bottom, 14)
                .background {
                    // A click next to a button would open the app.
                    Button(intent: PlaybackCommandIntent(.ignore)) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                }
                // macOS often misses the link on the artwork, and opens this instead.
                .widgetURL(URL(string: "com.github.kmikiy.spotmenu://card"))
        } dynamicIsland: { context in
            DynamicIsland {
                // Macs show the card above instead, but would spend time on drawing this.
                DynamicIslandExpandedRegion(.bottom) {}
            } compactLeading: {
                if context.state.pill.hasLeadingArtwork {
                    Artwork(artwork: context.state.artwork, size: 22)
                        .padding(.leading, 6)
                }
            } compactTrailing: {
                CompactText(state: context.state)
            } minimal: {
                Artwork(artwork: context.state.artwork, size: 22)
            }
            .contentMargins(.vertical, 0, for: .compactLeading)
            .contentMargins(.vertical, 0, for: .compactTrailing)
        }
    }
}

/// The menu bar gives each side 140 x 30 pt, padding included, and draws it at 80%.
private struct CompactText: View {
    let state: NowPlayingState

    var body: some View {
        let pill = state.pill
        let hasText = pill.showsTitle || pill.showsArtist
        HStack(spacing: 6) {
            if pill.showsArtwork && !pill.hasLeadingArtwork {
                Artwork(artwork: state.artwork, size: 22)
            }

            if hasText {
                VStack(alignment: .leading, spacing: -1) {
                    if pill.showsTitle {
                        ScrollingText(
                            state.title, .pillTitle, state, scrolls: state.scrollsText,
                            width: pill.textWidth)
                    }
                    // The next song may have none.
                    if pill.showsArtist && !state.artist.isEmpty {
                        ScrollingText(
                            state.artist, .pillArtist, state, scrolls: state.scrollsText,
                            width: pill.textWidth
                        )
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(width: pill.textWidth, alignment: .leading)
            }

            if pill.showsWaveform {
                Waveform(
                    state: state, animates: state.animatesWaveform,
                    bars: 6, barWidth: 1.5, gap: 1, height: 16)
            }
        }
        // For the same margin at both ends. With nothing on the leading side, macOS
        // also leaves out the 5 pt it adds there on screen, which are 6.25 here.
        .padding(.leading, pill.hasLeadingArtwork ? 4 : 12.25)
        .padding(.trailing, 6)
    }
}

private struct ScrollingText: View {
    let text: String
    let line: LiveActivityLine
    let state: NowPlayingState
    let scrolls: Bool

    init(
        _ text: String, _ line: LiveActivityLine, _ state: NowPlayingState, scrolls: Bool,
        width: CGFloat? = nil
    ) {
        self.text = text
        self.line = LiveActivityLine(font: line.font, width: width ?? line.width)
        self.state = state
        self.scrolls = scrolls
    }

    var body: some View {
        let label = Text(text).font(Font(line.font)).lineLimit(1)
        if line.fits(text) {
            // The menu bar offers less room than there is, which would cut it off.
            label.fixedSize()
        } else if !scrolls || state.scrollSteps == 0 {
            label.frame(width: line.width, alignment: .leading)
        } else {
            let fade: CGFloat = 10
            HStack(spacing: LiveActivityLine.gap) {
                label
                label
            }
            .fixedSize()
            .offset(x: -line.lap(text) * CGFloat(state.scrollStep) / CGFloat(state.scrollSteps))
            // The last step looks like the first, so going back there is invisible.
            .animation(.linear(duration: state.scrollStep == 0 ? 0.01 : 2), value: state.scrollStep)
            .frame(width: line.width, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        colors: [.black, .clear], startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: fade)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(text)
        }
    }
}

private struct Waveform: View {
    let state: NowPlayingState
    let animates: Bool
    let bars: Int
    /// As seen on screen, where everything is drawn at 80%.
    let barWidth: CGFloat
    let gap: CGFloat
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    private let stillHeights = [0.45, 1, 0.6, 0.85, 0.5, 0.7]

    var body: some View {
        // Every state has the same frame, so the pill keeps its width.
        HStack(spacing: gap / 0.8) {
            ForEach(0..<bars, id: \.self) { i in
                Group {
                    if state.isPlaying && animates {
                        MovingBar(index: i, width: barWidth / 0.8, height: height)
                    } else {
                        Capsule()
                            .frame(height: state.isPlaying ? height * stillHeights[i] : max(barWidth / 0.8, 3))
                    }
                }
                .frame(width: barWidth / 0.8, height: height)
            }
        }
        .foregroundStyle(color)
        .accessibilityElement()
        .accessibilityLabel(state.isPlaying ? "Playing" : "Paused")
    }

    /// From the artwork, but always bright or dark enough to see.
    private var color: Color {
        Color(
            hue: state.artwork?.hue ?? 0,
            saturation: min(state.artwork?.saturation ?? 0, 0.8),
            brightness: colorScheme == .dark ? 0.7 : 0.4)
    }
}

/// A wavy disc that turns behind a straight slot, so the bar's height follows the
/// disc's outline. One turn per bar keeps it cheap, and nothing can tilt.
private struct MovingBar: View {
    let index: Int
    let width: CGFloat
    let height: CGFloat

    private let periods = [3.4, 4.2, 3.8, 3.0, 4.0, 3.2]

    var body: some View {
        // The narrower, taller one rounds the corners, if they are big enough to see.
        let corner = width > 3 ? width / 4 : 0
        ZStack {
            slot(width: width, shorterBy: corner)
            if corner > 0 {
                slot(width: width - 2 * corner, shorterBy: 0)
            }
        }
    }

    private func slot(width: CGFloat, shorterBy inset: CGFloat) -> some View {
        WavyDisc(seed: Double(index), inset: inset)
            .frame(width: height, height: height)
            .spinning(every: periods[index])
            // Stretched, the outline is flat across the slot.
            .scaleEffect(x: 60)
            .frame(width: width, height: height)
            .clipped()
    }
}

/// A short Fourier series around a circle. Only even terms, which makes opposite
/// sides equal, so the bar grows up and down by the same amount.
private struct WavyDisc: Shape {
    let seed: Double
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(
                stride(from: 0, to: 360, by: 3).map { degrees in
                    let a = Double(degrees) * .pi / 180
                    let wave =
                        0.5 * cos(2 * a + seed) + 0.3 * cos(4 * a + 2.3 * seed)
                        + 0.2 * cos(6 * a + 4.1 * seed)
                    let radius = rect.height * (0.33 + 0.17 * wave) - inset
                    return CGPoint(
                        x: rect.midX + radius * cos(a), y: rect.midY + radius * sin(a))
                })
            path.closeSubpath()
        }
    }
}

/// Smooth looping motion, which Live Activities don't officially allow.
///
/// WidgetKit turns clock hands by itself with an effect that isn't public. It is
/// Codable, so it can be made from JSON without linking to it. If a macOS update
/// removes it, the bars stay still.
private enum ClockHand {
    static let type =
        _typeByName("9WidgetKit24_ClockHandRotationEffectV")
        as? any (Decodable & ViewModifier).Type

    static func spin(_ view: some View, every period: TimeInterval) -> AnyView {
        func apply<M: Decodable & ViewModifier>(_ type: M.Type) -> AnyView? {
            let json = #"{"anchor":[0.5,0.5],"period":\#(period),"timeZone":{"identifier":"GMT"},"honorIdealizedDate":false}"#
            guard let spin = try? JSONDecoder().decode(type, from: Data(json.utf8))
            else { return nil }
            return AnyView(view.modifier(spin))
        }
        return type.flatMap { apply($0) } ?? AnyView(view)
    }
}

extension View {
    fileprivate func spinning(every period: TimeInterval) -> some View {
        ClockHand.spin(self, every: period)
    }
}

private struct Artwork: View {
    let artwork: SavedArtwork?
    let size: CGFloat
    var turnsIn3D = false

    var body: some View {
        // Half a turn per song. Custom transitions don't run in Live
        // Activities, changed values do.
        let isMirrored = artwork?.isMirrored == true
        Group {
            if turnsIn3D {
                picture.rotation3DEffect(
                    .degrees(isMirrored ? 180 : 0), axis: (0, 1, 0), perspective: 0.4)
            } else {
                picture.scaleEffect(x: isMirrored ? -1 : 1)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: artwork)
        .accessibilityHidden(true)
    }

    private var picture: some View {
        Group {
            if let artwork,
                let file = SharedArtwork.folder?.appendingPathComponent(artwork.file),
                let image = NSImage(contentsOf: file)
            {
                Image(nsImage: image).resizable()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.5))
                    .frame(width: size, height: size)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.2))
    }
}

/// Sized like the system's own player. Everything is drawn at 80%.
private struct PlayerCard: View {
    let state: NowPlayingState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                HStack(spacing: 14) {
                    Artwork(artwork: state.artwork, size: 68, turnsIn3D: true)
                        .scaleEffect(state.isPlaying ? 1 : 0.8)
                        .opacity(state.isPlaying ? 1 : 0.6)
                    VStack(alignment: .leading, spacing: 2) {
                        ScrollingText(state.title, .cardTitle, state, scrolls: state.scrollsCardText)
                        ScrollingText(state.artist, .cardArtist, state, scrolls: state.scrollsCardText)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: LiveActivityLine.cardTitle.width, alignment: .leading)
                }
                .allowsHitTesting(false)
                .overlay {
                    // On top, because the turning artwork would swallow the clicks.
                    Link(destination: URL(string: "com.github.kmikiy.spotmenu://player")!) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open Player")
                }
                Waveform(
                    state: state, animates: state.animatesCardWaveform,
                    bars: 4, barWidth: 4, gap: 3, height: 26)
            }

            // PlaybackModel reports 1 when the length is unknown.
            if state.duration > 1 {
                Progress(state: state)
                    .padding(.top, 14)
            }

            HStack(spacing: 22) {
                skipButton(.previous, "Previous Track")
                Button(intent: PlaybackCommandIntent(.playPause)) {}
                    .buttonStyle(
                        SwapStyle(area: 62, isSwapped: !state.isPlaying) {
                            Image(systemName: "pause.fill").font(.system(size: 40))
                        } swapped: {
                            Image(systemName: "play.fill").font(.system(size: 40))
                        })
                    .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                skipButton(.next, "Next Track")
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                if let settings = URL(string: "com.github.kmikiy.spotmenu://settings") {
                    Link(destination: settings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("SpotMenu Settings")
                }
            }
            .overlay(alignment: .trailing) {
                if state.canLike {
                    Button(intent: PlaybackCommandIntent(.toggleLike)) {}
                        .buttonStyle(
                            SwapStyle(area: 36, isSwapped: state.isLiked) {
                                Image(systemName: "heart").font(.system(size: 20))
                            } swapped: {
                                Image(systemName: "heart.fill").font(.system(size: 20))
                            })
                        .accessibilityLabel(state.isLiked ? "Unlike" : "Like")
                }
            }
            .padding(.top, 6)
        }
        .frame(width: 316)
    }

    private func skipButton(
        _ command: PlaybackCommand, _ label: LocalizedStringKey
    ) -> some View {
        Button(intent: PlaybackCommandIntent(command)) {}
            .buttonStyle(SkipStyle(isForward: command == .next))
            .accessibilityLabel(label)
    }
}

/// Like the buttons of the system's own player: the icon shrinks away and the other
/// one grows in its place. The app's update needs about a second, so the new icon has
/// to stay until then, although the button is no longer pressed.
///
/// Not with a delay: on the real card, the button then got stuck. Instead, masks are moved and
/// enlarged so far that they only uncover the old icon at the end of a long animation.
/// 2 seconds is the most that macOS allows. Linear, as easing out would uncover it sooner.
/// The shrinking icon is a copy, because the real one is hidden in the meantime.
private struct SwapStyle<Icon: View, Swapped: View>: ButtonStyle {
    let area: CGFloat
    let isSwapped: Bool
    @ViewBuilder let icon: Icon
    @ViewBuilder let swapped: Swapped

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        ZStack {
            lasting(icon, isShown: !isSwapped, isPressed: isPressed)
            lasting(swapped, isShown: isSwapped, isPressed: isPressed)
            leaving(icon, isShown: !isSwapped, isPressed: isPressed)
            leaving(swapped, isShown: isSwapped, isPressed: isPressed)
        }
        .frame(width: area, height: area)
        .pressCircle(isPressed)
        .animation(.linear(duration: 0.01), value: isSwapped)
    }

    /// Grows if it's the other icon.
    private func lasting(
        _ content: some View, isShown: Bool, isPressed: Bool
    ) -> some View {
        content
            .frame(width: area, height: area)
            .mask {
                Rectangle()
                    .scaleEffect(isPressed && !isShown ? 10_000 : 1)
                    .offset(x: isPressed ? (isShown ? 100_000 : 0) : (isShown ? 0 : 2 * area))
            }
            .animation(
                isPressed
                    ? .linear(duration: 0.001) : .linear(duration: 2),
                value: isPressed)
            // Below 0 it's invisible, so it waits until the old icon is gone.
            .opacity(isPressed ? -1 : 1)
            .animation(.release(isPressed), value: isPressed)
            .scaleEffect(isPressed ? 0.05 : 1)
            .animation(.release(isPressed, bounce: 0.25), value: isPressed)
    }

    /// Covers the icon while pressed, then shrinks away.
    private func leaving(
        _ content: some View, isShown: Bool, isPressed: Bool
    ) -> some View {
        content
            .opacity(isPressed && isShown ? 1 : -1)
            .scaleEffect(isPressed ? 1 : 0.05)
            .animation(.release(isPressed), value: isPressed)
            .accessibilityHidden(true)
    }
}

/// Like the system's own player: both triangles move on, the front one disappears and
/// a new one appears behind them. Afterwards they look the same as before.
private struct SkipStyle: ButtonStyle {
    let isForward: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        ZStack {
            triangle(x: -1, size: isPressed ? 0.05 : 1)
            triangle(x: isPressed ? -1 : 1, size: 1)
            triangle(x: 1, size: isPressed ? 1 : 0.05)
        }
        .animation(.release(isPressed), value: isPressed)
        .scaleEffect(x: isForward ? 1 : -1)
        .frame(width: 62, height: 62)
        .pressCircle(isPressed)
    }

    private func triangle(x: CGFloat, size: CGFloat) -> some View {
        Image(systemName: "play.fill")
            .font(.system(size: 23))
            .scaleEffect(size, anchor: x < 0 ? .leading : .trailing)
            .opacity(size)
            .offset(x: x * 9)
    }
}

extension Animation {
    /// Pressing only prepares the start, so that short clicks show everything.
    fileprivate static func release(_ isPressed: Bool, bounce: Double = 0) -> Animation {
        isPressed ? .linear(duration: 0.001) : .spring(duration: 0.3, bounce: bounce)
    }
}

extension View {
    fileprivate func pressCircle(_ isPressed: Bool) -> some View {
        background {
            Circle()
                .fill(.primary)
                .opacity(isPressed ? 0.07 : 0)
                .animation(.easeOut(duration: isPressed ? 0.05 : 0.4), value: isPressed)
        }
        .contentShape(.circle)
    }
}

private struct Progress: View {
    let state: NowPlayingState

    var body: some View {
        HStack(spacing: 6) {
            if state.isPlaying {
                // The system advances these without updates from the app.
                let range = state.start...state.start.addingTimeInterval(state.duration)
                // Not Text(timerInterval:), which takes macOS much longer to draw.
                Text(range.lowerBound, style: .timer)
                    .frame(width: 44, alignment: .leading)
                bar(
                    ProgressView(timerInterval: range, countsDown: false) {
                    } currentValueLabel: {
                    })
                Text("−\(Text(range.upperBound, style: .timer))")
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44, alignment: .trailing)
            } else {
                Text(time(state.elapsed))
                    .frame(width: 44, alignment: .leading)
                bar(
                    ProgressView(
                        value: min(max(state.elapsed, 0), state.duration),
                        total: state.duration
                    ))
                Text("−\(time(state.duration - state.elapsed))")
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
        .tint(.primary)
    }

    /// LiveActivityScrubber in the app makes this draggable.
    private func bar(_ progress: some View) -> some View {
        progress
            .labelsHidden()
            .scaleEffect(y: 3)
            .frame(height: 12)
            .clipShape(.capsule)
            .opacity(0.6)
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 0))
            .formatted(.time(pattern: .minuteSecond))
    }
}
