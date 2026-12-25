import Foundation

/// macOS gives the previous, play/pause and next keys to the app that started
/// playing last, like a browser. This pins them, and headphone buttons, to one app.
///
/// Uses the private MediaRemote framework, which needs no permission for this. The
/// public way, an event tap, needs one to control the whole Mac.
@MainActor
enum MediaKeys {
    private typealias SetEnabled = @convention(c) (Bool) -> Void
    private typealias SetApp = @convention(c) (CFString) -> Void

    private static let functions: (setEnabled: SetEnabled, setApp: SetApp)? = {
        guard
            let framework = dlopen(
                "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
            let setEnabled = dlsym(
                framework, "MRMediaRemoteSetNowPlayingApplicationOverrideEnabled"),
            let setApp = dlsym(framework, "MRMediaRemoteSetOverriddenNowPlayingApplication")
        else { return nil }
        return (
            unsafeBitCast(setEnabled, to: SetEnabled.self), unsafeBitCast(setApp, to: SetApp.self)
        )
    }()

    private static var timer: Timer?

    static var canPin: Bool { functions != nil }

    /// Stays in place after SpotMenu quits, until it is set to nil.
    static func pin(to bundleIdentifier: String?) {
        guard let functions else { return }
        let wasPinned = timer != nil
        timer?.invalidate()
        timer = nil
        guard let bundleIdentifier else {
            // Only an app that has the keys itself can give them back
            if wasPinned {
                functions.setEnabled(true)
                functions.setEnabled(false)
            }
            return
        }
        functions.setApp(bundleIdentifier as CFString)
        // macOS only accepts an app that is running, and forgets it when it quits
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            functions.setApp(bundleIdentifier as CFString)
        }
    }
}
