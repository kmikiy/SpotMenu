import AppKit
import SwiftUI

extension Text {
    /// Moves text that doesn't fit around once when it changes, and when the mouse is over it.
    ///
    /// Not all the time: the screen has to be drawn again for every step, which took macOS 9% to
    /// 20% of a CPU core. Between the rounds this is a normal `Text`.
    func scrolling(_ text: String, font: NSFont, isOn: Bool) -> some View {
        modifier(Scrolling(text: text, font: font, isOn: isOn))
    }
}

private struct Scrolling: ViewModifier {
    let text: String
    let font: NSFont
    let isOn: Bool
    @State private var isMoving = false

    func body(content: Content) -> some View {
        content
            .opacity(isMoving ? 0 : 1)
            .overlay {
                if isOn {
                    MovingText(text: text, font: font, isMoving: $isMoving)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct MovingText: NSViewRepresentable {
    let text: String
    let font: NSFont
    @Binding var isMoving: Bool

    func makeNSView(context: Context) -> MovingTextView { MovingTextView() }

    func updateNSView(_ view: MovingTextView, context: Context) {
        view.onChange = { isMoving = $0 }
        view.show(text, font)
    }

    static func dismantleNSView(_ view: MovingTextView, coordinator: ()) { view.stop() }
}

/// A picture of the text, twice, that moves by whole points. CATextLayer looks different from the
/// text around it, and gets blurry in between pixels.
final class MovingTextView: NSView {
    static let gap: CGFloat = 30
    /// Points and steps per second
    static let speed: CGFloat = 30

    var onChange: (_ isMoving: Bool) -> Void = { _ in }
    private var text = ""
    private var font = NSFont.systemFont(ofSize: 13)
    private var strip: CALayer?
    private var start: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Clicks are for the button below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func mouseEntered(with event: NSEvent) { move() }

    /// The picture has the old colors and size.
    override func viewDidChangeEffectiveAppearance() { stop() }
    override func viewDidChangeBackingProperties() { stop() }
    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { stop() }
        super.setFrameSize(size)
    }

    func show(_ text: String, _ font: NSFont) {
        guard text != self.text || font != self.font else { return }
        (self.text, self.font) = (text, font)
        stop()
        start?.invalidate()
        start = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.move() }
        }
    }

    func stop() {
        guard let strip else { return }
        self.strip = nil
        strip.removeFromSuperlayer()
        // Not while SwiftUI is updating
        DispatchQueue.main.async { if self.strip == nil { self.onChange(false) } }
    }

    private func move() {
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        guard strip == nil, let window, window.occlusionState.contains(.visible),
            bounds.width > 0, width > bounds.width,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            let picture = picture(width: width, scale: window.backingScaleFactor)
        else { return }

        let strip = CALayer()
        strip.contents = picture
        strip.anchorPoint = .zero
        strip.frame = CGRect(
            x: 0, y: 0, width: width * 2 + Self.gap, height: bounds.height)
        layer?.addSublayer(strip)
        self.strip = strip
        onChange(true)

        let lap = Int(width + Self.gap)
        let animation = CAKeyframeAnimation(keyPath: "position.x")
        animation.values = (0...lap).map { -$0 }
        animation.calculationMode = .discrete
        animation.duration = Double(lap) / Self.speed
        animation.preferredFrameRateRange = CAFrameRateRange(
            minimum: 15, maximum: Float(Self.speed), preferred: Float(Self.speed))
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak strip] in
            // A new song may have replaced it
            if let self, let strip, self.strip === strip { stop() }
        }
        strip.add(animation, forKey: nil)
        CATransaction.commit()
    }

    func picture(width: CGFloat, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: width * 2 + Self.gap, height: bounds.height)
        guard
            let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                bitsPerComponent: 8, bytesPerRow: 0,
                space: window?.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        // Or it's thinner than the text it stands in for, which macOS smooths even though the
        // background is transparent
        context.setAllowsFontSmoothing(true)
        context.setShouldSmoothFonts(true)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let text = NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            let y = ((bounds.height - text.size().height) / 2 * scale).rounded() / scale
            for x in [0, width + Self.gap] { text.draw(at: CGPoint(x: x, y: y)) }
        }
        return context.makeImage()
    }
}
