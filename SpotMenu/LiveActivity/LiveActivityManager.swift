import ActivityKit
import AppKit

enum LiveActivityStep: Equatable {
    case nothing, start, update, end

    /// The card hangs below the pill, so while it is open the pill keeps its size and
    /// stays. Otherwise the card would move, or close, on a click on next or pause.
    static func wanted(
        _ state: NowPlayingState?,
        shown: NowPlayingState?,
        isHidden: Bool,
        isOpen: @autoclosure () -> Bool
    ) -> NowPlayingState? {
        guard var state else { return nil }
        guard let shown, isHidden || state.pill != shown.pill, isOpen() else {
            return isHidden ? nil : state
        }
        state.pill = shown.pill
        return state
    }

    /// macOS ends a Live Activity after 8 hours, so replace it before that.
    static let renewAfter: TimeInterval = 7 * 60 * 60

    /// - Parameters:
    ///   - wanted: What should be on screen, or nil if no player is running.
    ///   - shown: What is on screen, or nil if there is no activity.
    ///   - age: Seconds since the activity on screen was started.
    ///   - dismissed: Whether the user removed the activity themselves.
    static func next(
        wanted: NowPlayingState?,
        shown: NowPlayingState?,
        age: TimeInterval,
        dismissed: Bool
    ) -> LiveActivityStep {
        guard let wanted else { return shown == nil ? .nothing : .end }
        guard let shown else {
            return wanted.isPlaying && !dismissed ? .start : .nothing
        }
        if age >= renewAfter { return .start }
        return wanted.looksSame(as: shown) ? .nothing : .update
    }
}

@available(macOS 27.3, *)
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private typealias NowPlaying = Activity<NowPlayingAttributes>

    private let authorization = ActivityAuthorizationInfo()
    private var activity: NowPlaying?
    private var shown: NowPlayingState?
    private var startedAt = Date.distantPast
    private var retryAt = Date.distantPast
    private var sentAt = Date.distantPast
    private var isWaiting = false
    private var isStarting = false
    private var startFailed = false
    private var dismissed = false
    private var playedAt = Date.distantPast

    /// True when the regular menu bar item has to stand in for the activity.
    var needsFallback: Bool {
        !authorization.areActivitiesEnabled || (startFailed && activity == nil)
    }

    private init() {
        // Left over from a crash or force quit.
        for old in NowPlaying.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        // The menu bar item stands in while they are off in System Settings
        let changes = authorization.activityEnablementUpdates
        Task {
            for await _ in changes {
                NotificationCenter.default.post(name: .contentModelDidUpdate, object: nil)
            }
        }
    }

    /// Cheap when nothing changed.
    func sync(_ state: NowPlayingState?, hidesWhenPaused: Bool) {
        let isPlaying = state?.isPlaying == true
        // The last sync may be long ago, and `shown` is what it left
        if isPlaying || shown?.isPlaying == true { playedAt = Date() }
        // Not at once, like the Live Activities of macOS
        let isHidden = hidesWhenPaused && Date().timeIntervalSince(playedAt) > 3
        if hidesWhenPaused, !isPlaying, !isHidden {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) {
                NotificationCenter.default.post(name: .contentModelDidUpdate, object: nil)
            }
        }
        let wanted = LiveActivityStep.wanted(
            state, shown: shown, isHidden: isHidden,
            isOpen: LiveActivityScrubber.cardWindow() != nil)
        let age = Date().timeIntervalSince(startedAt)

        if let state = activity?.activityState,
            state == .ended || state == .dismissed
        {
            // Gone early means the user removed it. Gone late means it expired,
            // for example while the Mac was asleep.
            dismissed = age < LiveActivityStep.renewAfter
            activity = nil
            shown = nil
        }
        // Off, or no player: start at once the next time.
        if state == nil { showAgain() }

        switch LiveActivityStep.next(
            wanted: wanted, shown: shown, age: age, dismissed: dismissed)
        {
        case .nothing:
            break
        case .start:
            if let wanted { start(wanted) }
        case .update:
            guard let activity, let wanted else { return }
            // macOS needs about half a second to draw an update, and doesn't show it
            // if another one arrives in the meantime.
            let wait = sentAt.timeIntervalSinceNow + 0.75
            if wait > 0 {
                guard !isWaiting else { return }
                isWaiting = true
                Task {
                    try? await Task.sleep(for: .seconds(wait))
                    isWaiting = false
                    NotificationCenter.default.post(name: .contentModelDidUpdate, object: nil)
                }
                return
            }
            sentAt = Date()
            shown = wanted
            Task { await activity.update(.init(state: wanted, staleDate: nil)) }
        case .end:
            let old = activity
            activity = nil
            shown = nil
            Task { await old?.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Brings the activity back after the user removed it.
    func showAgain() {
        dismissed = false
        retryAt = .distantPast
    }

    /// Ends the activity before the app quits; its buttons need a running app.
    func endBeforeQuit() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for old in Activity<NowPlayingAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    private func start(_ state: NowPlayingState) {
        guard !isStarting, Date() >= retryAt else { return }
        isStarting = true

        Task {
            defer {
                isStarting = false
                // The song may have changed, or the menu bar item has to stand in
                NotificationCenter.default.post(name: .contentModelDidUpdate, object: nil)
            }

            // ponytail: only a "foreground" app may start an activity, and macOS
            // 27.3 counts any ordered-in window, even an off-screen 1x1 one. If
            // Apple closes that, needsFallback brings the menu bar item back;
            // then start from a LiveActivityIntent instead.
            let window = NSPanel(
                contentRect: NSRect(x: -20000, y: -20000, width: 1, height: 1),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.orderFrontRegardless()
            defer { window.close() }

            // The window takes about 0.1 s to register.
            for _ in 0..<40 {
                do {
                    let old = activity
                    activity = try NowPlaying.request(
                        attributes: NowPlayingAttributes(),
                        content: .init(state: state, staleDate: nil)
                    )
                    shown = state
                    startedAt = Date()
                    startFailed = false
                    await old?.end(nil, dismissalPolicy: .immediate)
                    return
                } catch ActivityAuthorizationError.visibility {
                    try? await Task.sleep(for: .milliseconds(50))
                } catch {
                    print("Live Activity failed to start: \(error)")
                    break
                }
            }
            startFailed = true
            retryAt = Date().addingTimeInterval(60)
        }
    }
}
