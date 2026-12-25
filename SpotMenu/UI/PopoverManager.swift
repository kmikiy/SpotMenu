import SwiftUI

class PopoverManager {
    /// Made when it's first opened. Many only use the Live Activity.
    private lazy var window = makeWindow()
    private let makeWindow: () -> PopoverWindow
    private(set) var isShown = false

    init<Content: View>(contentView: Content) {
        makeWindow = { PopoverWindow(rootView: contentView) }
    }

    var onChange: (_ isShown: Bool) -> Void = { _ in }

    func toggle(relativeTo button: NSStatusBarButton?) {
        guard let button = button else { return }

        if isShown {
            dismiss()
        } else {
            show(relativeTo: button)
        }
    }

    private func show(relativeTo button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }

        let anchor = Self.anchor(
            button: buttonWindow.convertToScreen(
                button.convert(button.bounds, to: nil)
            ),
            mouse: NSEvent.mouseLocation,
            screens: NSScreen.screens.map(\.frame)
        )
        guard
            let screen = NSScreen.screens.first(where: {
                NSMouseInRect(anchor, $0.frame, false)
            }) ?? buttonWindow.screen
        else { return }

        let popoverSize = window.frame.size

        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        let spacingBelowMenuBar: CGFloat = 0
        let totalOffset = menuBarHeight + spacingBelowMenuBar

        let popoverY = screen.frame.maxY - totalOffset - popoverSize.height
        let popoverX = anchor.x - popoverSize.width / 2

        window.setFrameOrigin(NSPoint(x: popoverX, y: popoverY))
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        isShown = true
        onChange(true)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = 1
        }
    }

    /// The item is in the menu bar of every screen, but the button is only in one of them,
    /// and not always in the clicked one. Then the mouse is the best guess.
    static func anchor(button: NSRect, mouse: NSPoint, screens: [NSRect]) -> NSPoint {
        let clicked = screens.first {
            // Taller than any menu bar, with or without a notch.
            NSMouseInRect(
                mouse, NSRect(x: $0.minX, y: $0.maxY - 50, width: $0.width, height: 50), false)
        }
        if let clicked, !clicked.intersects(button) { return mouse }
        return NSPoint(x: button.midX, y: button.midY)
    }

    func dismiss() {
        guard isShown else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = 0
        } completionHandler: {
            self.window.orderOut(nil)
            self.window.alphaValue = 1
            self.isShown = false
            self.onChange(false)
        }
    }
}
