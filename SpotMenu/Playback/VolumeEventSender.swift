import Foundation

/// Sets a player's `sound volume` via Apple Events on a background queue.
///
/// Compared to running `NSAppleScript` on the main thread for every slider
/// tick, this skips script compilation, never blocks the UI, and coalesces
/// updates: while one event is in flight only the newest value is kept, so
/// the player always catches up to the slider without a backlog.
final class VolumeEventSender {
    static let shared = VolumeEventSender()

    private let queue = DispatchQueue(
        label: "SpotMenu.VolumeEventSender",
        qos: .userInteractive
    )
    private let lock = NSLock()
    private var pending: (bundleIdentifier: String, volume: Int)?
    private var isDraining = false

    func setVolume(_ volume: Int, bundleIdentifier: String) {
        lock.lock()
        pending = (bundleIdentifier, min(max(volume, 0), 100))
        let shouldStart = !isDraining
        isDraining = true
        lock.unlock()

        if shouldStart {
            queue.async { [weak self] in self?.drain() }
        }
    }

    private func drain() {
        while true {
            lock.lock()
            guard let next = pending else {
                isDraining = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()

            // Wait for the reply so the next value is only sent once the player
            // has applied this one; errors (e.g. player not running) are ignored.
            PlayerEvent.set(
                "pVol", to: NSAppleEventDescriptor(int32: Int32(next.volume)),
                in: next.bundleIdentifier, timeout: 1)
        }
    }
}
