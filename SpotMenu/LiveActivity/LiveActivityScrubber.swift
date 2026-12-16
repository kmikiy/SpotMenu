import AppKit

/// Dragging the Live Activity's progress bar. Live Activities only know clicks, so
/// this finds the open card on screen, draws a bar over its own, and follows the mouse.
///
/// ponytail: relies on the layout of PlayerCard and on the card's window belonging to
/// MenuBarAgent. If that changes, the bar just stops reacting. Another app's open card
/// looks the same from here, so a click at the same spot in it would also seek.
@MainActor
final class LiveActivityScrubber {
    private var panel: NSPanel?
    private var monitor: Any?
    /// Whether the last click was on the artwork or the text next to it.
    private(set) var clickedSong = false

    /// The card is centered at the top of its window, which is as large as cards can get.
    nonisolated static func bar(inWindow window: CGRect) -> CGRect {
        CGRect(x: window.midX - 86.4, y: window.minY + 88 - 5, width: 172.8, height: 10)
    }

    nonisolated static func song(inWindow window: CGRect) -> CGRect {
        CGRect(x: window.midX - 126.4, y: window.minY + 17, width: 216.6, height: 57)
    }

    nonisolated static func fraction(at x: CGFloat, in bar: CGRect) -> Double {
        min(max((x - bar.minX) / bar.width, 0), 1)
    }

    /// Call for every mouse down; `seek` gets a position from 0 to 1 on release.
    func mouseDown(canSeek: Bool, seek: @escaping (Double) -> Void) {
        guard monitor == nil, let top = NSScreen.screens.first?.frame.maxY else { return }
        // Windows are measured from the top, the mouse from the bottom.
        func mouse() -> CGPoint {
            CGPoint(x: NSEvent.mouseLocation.x, y: top - NSEvent.mouseLocation.y)
        }
        clickedSong = false
        guard let window = Self.cardWindow() else { return }
        clickedSong = Self.song(inWindow: window).contains(mouse())
        let bar = Self.bar(inWindow: window)
        guard canSeek, bar.insetBy(dx: -6, dy: -7).contains(mouse()) else { return }

        let view = BarView(frame: NSRect(origin: .zero, size: bar.size))
        view.fraction = Self.fraction(at: mouse().x, in: bar)
        let panel = NSPanel(
            contentRect: NSRect(
                x: bar.minX, y: top - bar.maxY, width: bar.width, height: bar.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.contentView = view
        panel.orderFrontRegardless()
        self.panel = panel

        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) {
            [weak self] event in
            view.fraction = Self.fraction(at: mouse().x, in: bar)
            guard event.type == .leftMouseUp else { return }
            seek(view.fraction)
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        // Until macOS has drawn the card with the new position
        let panel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.25
                panel?.animator().alphaValue = 0
            } completionHandler: {
                panel?.close()
            }
        }
    }

    /// The open card's window, or nil while it is closed.
    static func cardWindow() -> CGRect? {
        let windows =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        for window in windows ?? [] {
            guard window[kCGWindowOwnerName as String] as? String == "MenuBarAgent",
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                // Its menus are shorter.
                frame.height > 400, frame.width < 600
            else { continue }
            return frame
        }
        return nil
    }
}

/// Looks like the bar it covers. The card is dark in light mode too, so the colors are
/// fixed, and opaque to hide the bar below.
private final class BarView: NSView {
    var fraction = 0.0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            .addClip()
        NSColor(srgbRed: 0.33, green: 0.34, blue: 0.38, alpha: 1).setFill()
        bounds.fill()
        NSColor(srgbRed: 0.69, green: 0.69, blue: 0.71, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: bounds.width * fraction, height: bounds.height).fill()
    }
}
