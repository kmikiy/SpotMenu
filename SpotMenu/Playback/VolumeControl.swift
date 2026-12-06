import SwiftUI

/// Speaker icon that reveals a vertical volume slider above itself on hover.
/// Clicking the icon toggles mute.
struct VolumeControl: View {
    @Binding var volume: Double  // 0...100
    let foregroundColor: Color
    /// Color scheme for the popup's material so it contrasts with the foreground.
    let popupColorScheme: ColorScheme
    let onToggleMute: () -> Void

    @State private var isIconHovered = false
    @State private var isPopupHovered = false
    @State private var isDragging = false
    @State private var isPopupVisible = false
    @State private var hideWorkItem: DispatchWorkItem?

    private let iconSize = CGSize(width: 22, height: 20)
    private let popupGap: CGFloat = 6

    var body: some View {
        Button(action: onToggleMute) {
            speakerIcon
                .frame(width: iconSize.width, height: iconSize.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isIconHovered = hovering
            refreshPopupVisibility()
        }
        .overlay(alignment: .bottom) {
            if isPopupVisible {
                popup
                    .offset(y: -iconSize.height)
                    .transition(
                        .opacity.combined(
                            with: .scale(scale: 0.85, anchor: .bottom)
                        )
                    )
            }
        }
    }

    @ViewBuilder
    private var speakerIcon: some View {
        if volume <= 0 {
            Image(systemName: "speaker.slash.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(foregroundColor)
        } else {
            Image(
                systemName: "speaker.wave.3.fill",
                variableValue: volume / 100
            )
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(foregroundColor)
        }
    }

    private var popup: some View {
        VStack(spacing: 0) {
            VerticalVolumeSlider(
                value: $volume,
                foregroundColor: foregroundColor,
                onEditingChanged: { editing in
                    isDragging = editing
                    refreshPopupVisibility()
                }
            )
            .frame(width: 14, height: 84)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    foregroundColor.opacity(0.15),
                    lineWidth: 0.5
                )
            )
            .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 2)
            .environment(\.colorScheme, popupColorScheme)

            // Invisible bridge over the gap so moving the cursor from the
            // icon to the slider doesn't count as leaving.
            Color.clear.frame(width: 30, height: popupGap)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isPopupHovered = hovering
            refreshPopupVisibility()
        }
    }

    private func refreshPopupVisibility() {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if isIconHovered || isPopupHovered || isDragging {
            if !isPopupVisible {
                withAnimation(.easeOut(duration: 0.15)) {
                    isPopupVisible = true
                }
            }
        } else {
            let workItem = DispatchWorkItem {
                withAnimation(.easeIn(duration: 0.15)) {
                    isPopupVisible = false
                }
            }
            hideWorkItem = workItem
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.25,
                execute: workItem
            )
        }
    }
}

/// A compact vertical version of `CustomSlider` for 0...100 values.
struct VerticalVolumeSlider: View {
    @Binding var value: Double
    let foregroundColor: Color
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var isDragging = false

    private let trackWidth: CGFloat = 3
    private let thumbSize: CGFloat = 14
    private let range: ClosedRange<Double> = 0...100

    var body: some View {
        GeometryReader { geometry in
            // The track runs between the thumb's centers at 0 and 100, so the
            // filled part is exactly `value` percent of it (like Spotify's bar).
            let trackLength = max(geometry.size.height - thumbSize, 1)
            let filled = CGFloat(fraction) * trackLength

            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: trackWidth, height: trackLength)
                    .padding(.bottom, thumbSize / 2)

                Capsule()
                    .fill(foregroundColor)
                    .frame(width: trackWidth, height: filled)
                    .padding(.bottom, thumbSize / 2)

                Circle()
                    .fill(foregroundColor)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                    .offset(y: -filled)
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height,
                alignment: .bottom
            )
            .animation(
                isDragging ? nil : .easeInOut(duration: 0.15),
                value: value
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let fromBottom =
                            geometry.size.height - drag.location.y
                            - thumbSize / 2
                        let clamped = min(max(0, fromBottom), trackLength)
                        let relative = Double(clamped / trackLength)
                        value =
                            range.lowerBound
                            + (range.upperBound - range.lowerBound) * relative
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
    }

    /// Current value as a 0...1 fraction of the range.
    private var fraction: Double {
        let clampedValue = max(range.lowerBound, min(range.upperBound, value))
        return (clampedValue - range.lowerBound)
            / (range.upperBound - range.lowerBound)
    }
}

#Preview {
    struct PreviewHost: View {
        @State private var volume: Double = 60
        var body: some View {
            ZStack(alignment: .bottomLeading) {
                Color.blue.opacity(0.6)
                VolumeControl(
                    volume: $volume,
                    foregroundColor: .white,
                    popupColorScheme: .dark,
                    onToggleMute: { volume = volume > 0 ? 0 : 60 }
                )
                .padding(24)
            }
            .frame(width: 300, height: 220)
        }
    }
    return PreviewHost()
}
