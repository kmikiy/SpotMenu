import CoreServices
import Foundation

/// Sets a player's `sound volume` via raw Apple Events on a background queue.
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

            Self.sendSetVolumeEvent(
                volume: next.volume,
                bundleIdentifier: next.bundleIdentifier
            )
        }
    }

    /// Equivalent of `tell application id "<bundle>" to set sound volume to N`.
    private static func sendSetVolumeEvent(
        volume: Int,
        bundleIdentifier: String
    ) {
        // `sound volume` is property 'pVol' in both Spotify's and Music's sdef.
        let soundVolumeProperty: DescType = 0x7056_6F6C  // 'pVol'

        let specifier = NSAppleEventDescriptor.record()
        specifier.setDescriptor(
            NSAppleEventDescriptor(typeCode: DescType(cProperty)),
            forKeyword: AEKeyword(keyAEDesiredClass)
        )
        specifier.setDescriptor(
            NSAppleEventDescriptor.null(),
            forKeyword: AEKeyword(keyAEContainer)
        )
        specifier.setDescriptor(
            NSAppleEventDescriptor(enumCode: DescType(formPropertyID)),
            forKeyword: AEKeyword(keyAEKeyForm)
        )
        specifier.setDescriptor(
            NSAppleEventDescriptor(typeCode: soundVolumeProperty),
            forKeyword: AEKeyword(keyAEKeyData)
        )
        guard
            let objectSpecifier = specifier.coerce(
                toDescriptorType: DescType(typeObjectSpecifier)
            )
        else { return }

        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: AEEventClass(kAECoreSuite),
            eventID: AEEventID(kAESetData),
            targetDescriptor: NSAppleEventDescriptor(
                bundleIdentifier: bundleIdentifier
            ),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(objectSpecifier, forKeyword: AEKeyword(keyDirectObject))
        event.setParam(
            NSAppleEventDescriptor(int32: Int32(volume)),
            forKeyword: AEKeyword(keyAEData)
        )

        // Wait for the reply so the next value is only sent once the player
        // has applied this one; errors (e.g. player not running) are ignored.
        _ = try? event.sendEvent(options: [.waitForReply], timeout: 1)
    }
}
