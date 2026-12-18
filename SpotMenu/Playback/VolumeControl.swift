import SwiftUI

/// Works like the one in Music: a click on the speaker opens the volume bar, the next one mutes,
/// and it closes when the mouse leaves. It doesn't move anything: hide what is next to it while
/// `isOpen`.
struct VolumeControl: View {
    @Binding var volume: Double  // 0...100
    let color: Color
    let barWidth: CGFloat
    var isGlass = false
    @Binding var isOpen: Bool
    let onToggleMute: () -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        HStack(spacing: 0) {
            speaker
            BarSlider(
                value: $volume, range: 0...100, color: color,
                onDragging: { isDragging = $0 }
            )
            .frame(width: isOpen ? barWidth : 0)
            .padding(.horizontal, isOpen ? 8 : 0)
            .opacity(isOpen ? 1 : 0)
        }
        .frame(height: 28)
        .background { bubble.padding(.horizontal, -4) }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .frame(width: 26, alignment: .leading)
        .zIndex(1)
        .task(id: isHovered || isDragging) {
            guard isOpen, !isHovered, !isDragging else { return }
            // Forgives leaving it for a moment
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { setOpen(false) }
        }
        .accessibilityRepresentation {
            HStack {
                Button(volume > 0 ? "Mute" : "Unmute", action: onToggleMute)
                Slider(value: $volume, in: 0...100, step: 5) { Text("Volume") }
            }
        }
    }

    @ViewBuilder
    private var bubble: some View {
        if #available(macOS 26, *), isGlass {
            Color.clear.glassEffect(
                isOpen ? .clear.tint((color == .white ? Color.black : .white).opacity(0.25)) : .identity,
                in: .capsule)
        } else {
            Capsule().fill(color.opacity(isOpen ? 0.15 : 0))
        }
    }

    private func setOpen(_ open: Bool) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { isOpen = open }
    }

    private var speaker: some View {
        Button {
            if isOpen { onToggleMute() } else { setOpen(true) }
        } label: {
            Image(
                systemName: volume > 0 ? "speaker.wave.3.fill" : "speaker.slash.fill",
                variableValue: volume / 100
            )
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(color)
            .frame(width: 26, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A thick bar without a knob, like the system's player.
struct BarSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let color: Color
    var onDragging: (Bool) -> Void = { _ in }

    @GestureState private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                color.opacity(0.25)
                color.opacity(0.9)
                    .frame(width: geometry.size.width * fraction)
                    .animation(isDragging ? nil : .easeInOut(duration: 0.15), value: value)
            }
            .frame(height: isDragging ? 11 : 7)
            .clipShape(Capsule())
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isDragging)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, isDragging, _ in isDragging = true }
                    .onChanged { drag in
                        let relative = min(max(0, drag.location.x / geometry.size.width), 1)
                        value =
                            range.lowerBound
                            + (range.upperBound - range.lowerBound) * Double(relative)
                    }
            )
        }
        .frame(height: 20)
        .onChange(of: isDragging, perform: onDragging)
    }

    private var fraction: CGFloat {
        let clamped = max(range.lowerBound, min(range.upperBound, value))
        return CGFloat((clamped - range.lowerBound) / (range.upperBound - range.lowerBound))
    }
}
