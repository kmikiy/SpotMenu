import SwiftUI

/// The popover or the Live Activity on a bit of desktop, for the welcome window.
struct WelcomePicture<Item: View, Content: View>: View {
    /// What is in the menu bar.
    @ViewBuilder let item: Item
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Spacer()
                item
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text("9:41")
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(.black.opacity(0.25))
            content
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .frame(width: 300, height: 300)
        .background(
            LinearGradient(
                colors: [.teal, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

/// Looks like the one in SpotMenuLiveActivity, which only the extension can draw.
struct LiveActivityPicture: View {
    let example: PlaybackModel
    let titleFirst: Bool

    private var lines: [String] {
        LiveActivityLine.order(
            title: example.title, artist: example.artist, titleFirst: titleFirst)
    }

    var body: some View {
        WelcomePicture {
            pill
        } content: {
            card
        }
    }

    private var pill: some View {
        HStack(spacing: 6) {
            cover(18)
            VStack(alignment: .leading, spacing: -1) {
                Text(lines[0]).font(.system(size: 9.5, weight: .semibold))
                Text(lines[1]).font(.system(size: 9)).opacity(0.7)
            }
            waveform([0.45, 1, 0.6, 0.85, 0.5, 0.7], width: 1.5, gap: 1, height: 12)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(.black, in: .capsule)
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                cover(54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lines[0]).font(.system(size: 13, weight: .semibold))
                    Text(lines[1]).font(.system(size: 12)).opacity(0.7)
                }
                Spacer()
                waveform([0.6, 1, 0.75, 0.45], width: 4, gap: 3, height: 22)
            }
            Capsule().fill(.white.opacity(0.25))
                .frame(height: 5)
                .overlay(alignment: .leading) {
                    Capsule().frame(width: 244 * example.currentTime / example.totalTime)
                }
                .padding(.top, 14)
            HStack {
                Text(formatTime(example.currentTime, styleMatching: example.totalTime))
                Spacer()
                Text(
                    "-"
                        + formatTime(
                            example.totalTime - example.currentTime,
                            styleMatching: example.totalTime))
            }
            .font(.system(size: 9).monospacedDigit())
            .opacity(0.7)
            .padding(.top, 4)
            HStack(spacing: 30) {
                Image(systemName: "backward.fill").font(.system(size: 20))
                Image(systemName: "pause.fill").font(.system(size: 30))
                Image(systemName: "forward.fill").font(.system(size: 20))
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) { Image(systemName: "gearshape").opacity(0.7) }
            .overlay(alignment: .trailing) { Image(systemName: "heart.fill") }
            .font(.system(size: 15))
            .padding(.top, 8)
        }
        .padding(16)
        .frame(width: 276)
        .background(.black.opacity(0.85), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func cover(_ size: CGFloat) -> some View {
        example.image?
            .resizable()
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.2))
    }

    private func waveform(
        _ heights: [CGFloat], width: CGFloat, gap: CGFloat, height: CGFloat
    ) -> some View {
        HStack(spacing: gap) {
            ForEach(heights.indices, id: \.self) { i in
                Capsule().frame(width: width, height: height * heights[i])
            }
        }
        .foregroundStyle(.pink)
    }
}

extension Image {
    /// A sunset over the sea.
    static let exampleCover = Image(size: CGSize(width: 300, height: 300)) { context in
        let sky = Gradient(colors: [.indigo, .purple, .pink, .orange])
        context.fill(
            Path(CGRect(x: 0, y: 0, width: 300, height: 300)),
            with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: 210)))
        context.fill(
            Path(ellipseIn: CGRect(x: 90, y: 110, width: 120, height: 120)), with: .color(.yellow))
        context.fill(
            Path(CGRect(x: 0, y: 190, width: 300, height: 110)),
            with: .linearGradient(
                Gradient(colors: [.blue, .indigo]), startPoint: CGPoint(x: 0, y: 190),
                endPoint: CGPoint(x: 0, y: 300)))
        for i in 0..<6 {
            let width = 120 - CGFloat(i) * 14
            context.fill(
                Path(
                    roundedRect: CGRect(
                        x: 150 - width / 2, y: 198 + CGFloat(i) * 16, width: width, height: 6),
                    cornerRadius: 3),
                with: .color(.yellow.opacity(0.8)))
        }
    }
}
