import AppKit
import CoreServices

/// Apple Events without AppleScript, which takes 8 MB and much longer.
///
/// The codes are in the player's scripting dictionary. Unlike AppleScript, these never
/// start the player.
enum PlayerEvent {
    /// `get <property>` or `get <property> of current track`
    static func get(
        _ property: String, ofTrack: Bool = false, from app: String
    ) -> NSAppleEventDescriptor? {
        let track = ofTrack ? specifier("pTrk") : .null()
        guard let track, let target = specifier(property, of: track) else { return nil }
        return send("core", "getd", [keyDirectObject: target], to: app)?
            .paramDescriptor(forKeyword: keyDirectObject)
    }

    /// `get data of artwork 1 of current track`, which only Apple Music has
    static func artwork(from app: String) -> Data? {
        guard let track = specifier("pTrk"),
            let artwork = specifier(
                class: code("cArt"), form: DescType(formAbsolutePosition),
                key: NSAppleEventDescriptor(int32: 1), of: track),
            let data = specifier("pPCT", of: artwork)
        else { return nil }
        return send("core", "getd", [keyDirectObject: data], to: app)?
            .paramDescriptor(forKeyword: keyDirectObject)?.data
    }

    /// `play` and the like. Starts the player if needed, which only AppleScript can do.
    static func command(_ name: String, _ eventClass: String, _ id: String, to app: String) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty {
            _ = runAppleScript("tell application id \"\(app)\" to \(name)")
        } else {
            send(eventClass, id, to: app)
        }
    }

    /// `set <property> to <value>`
    static func set(
        _ property: String, to value: NSAppleEventDescriptor, in app: String,
        timeout: TimeInterval = TimeInterval(kAEDefaultTimeout)
    ) {
        guard let target = specifier(property) else { return }
        send(
            "core", "setd", [keyDirectObject: target, keyAEData: value], to: app, timeout: timeout)
    }

    /// The reply, or nil when the player isn't running or refuses.
    @discardableResult
    static func send(
        _ eventClass: String, _ id: String, _ parameters: [AEKeyword: NSAppleEventDescriptor] = [:],
        to app: String, timeout: TimeInterval = TimeInterval(kAEDefaultTimeout)
    ) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: code(eventClass),
            eventID: code(id),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: app),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        for (key, value) in parameters { event.setParam(value, forKeyword: key) }
        return try? event.sendEvent(options: .waitForReply, timeout: timeout)
    }

    static func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }

    private static func specifier(
        _ property: String, of container: NSAppleEventDescriptor = .null()
    ) -> NSAppleEventDescriptor? {
        specifier(
            class: DescType(cProperty), form: DescType(formPropertyID),
            key: NSAppleEventDescriptor(typeCode: code(property)), of: container)
    }

    private static func specifier(
        class desiredClass: DescType, form: DescType, key: NSAppleEventDescriptor,
        of container: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor? {
        let record = NSAppleEventDescriptor.record()
        let values = [
            keyAEDesiredClass: NSAppleEventDescriptor(typeCode: desiredClass),
            keyAEContainer: container,
            keyAEKeyForm: NSAppleEventDescriptor(enumCode: form),
            keyAEKeyData: key,
        ]
        for (key, value) in values { record.setDescriptor(value, forKeyword: AEKeyword(key)) }
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier))
    }
}
