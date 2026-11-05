// Compiled into both the app and the SpotMenuLiveActivity extension.
import ActivityKit
import AppIntents
import AppKit
import SwiftUI

struct NowPlayingState: Codable, Hashable {
    var title: String
    var artist: String
    var isPlaying: Bool
    var duration: TimeInterval = 0
    /// Playback position at `date`.
    var elapsed: TimeInterval = 0
    var date = Date()
    var artwork: SavedArtwork? = nil
    var pill = PillLayout()
    var showsTitleFirst = false
    var animatesWaveform = false
    var animatesCardWaveform = true
    var canLike = false
    var isLiked = false
    /// Text that doesn't fit is cut off otherwise.
    var scrollsText = false
    var scrollsCardText = false
    /// How far it has moved around, from 0 to `scrollSteps`.
    var scrollStep = 0
    var scrollSteps = 0

    /// When the track would have started had it played without a pause.
    var start: Date { date.addingTimeInterval(-elapsed) }

    /// The progress bar moves by itself, so only a seek counts as a change.
    func looksSame(as other: NowPlayingState) -> Bool {
        let drift =
            isPlaying
            ? start.timeIntervalSince(other.start) : elapsed - other.elapsed
        return title == other.title && artist == other.artist
            && isPlaying == other.isPlaying && duration == other.duration
            && artwork == other.artwork
            && pill == other.pill && showsTitleFirst == other.showsTitleFirst
            && animatesWaveform == other.animatesWaveform
            && animatesCardWaveform == other.animatesCardWaveform
            && scrollsText == other.scrollsText && scrollsCardText == other.scrollsCardText
            && canLike == other.canLike && isLiked == other.isLiked
            && scrollStep == other.scrollStep && scrollSteps == other.scrollSteps
            && abs(drift) < 2
    }
}

/// What decides the pill's size. The opened card always shows everything.
struct PillLayout: Codable, Hashable {
    var showsTitle = true
    var showsArtist = true
    var showsArtwork = true
    var showsWaveform = true
    var textWidth = LiveActivityLine.pillTop.width

    /// Alone, the artwork goes where everything else is, see CompactText.
    var hasLeadingArtwork: Bool {
        showsArtwork && (showsTitle || showsArtist || showsWaveform)
    }
}

/// The Live Activity's text. The app needs to know too whether it fits.
struct LiveActivityLine {
    let font: NSFont
    var width: CGFloat

    static let pillTop = Self(font: .systemFont(ofSize: 12, weight: .semibold), width: 96)
    static let pillBottom = Self(font: .systemFont(ofSize: 11), width: 96)
    static let cardTop = Self(font: .systemFont(ofSize: 16, weight: .semibold), width: 188)
    static let cardBottom = Self(font: .systemFont(ofSize: 15), width: 188)

    /// What to show, top line first. A single line gets the top one's style.
    static func order(title: String, artist: String, titleFirst: Bool) -> [String] {
        (titleFirst ? [title, artist] : [artist, title]).filter { !$0.isEmpty }
    }

    /// As wide as the widest line.
    static func pillWidth(_ texts: [String], scrolls: Bool) -> CGFloat {
        zip([pillTop, pillBottom], texts).map { $0.usedWidth($1, scrolls: scrolls) }.max() ?? 0
    }

    /// Between the end of scrolling text and its repetition.
    static let gap: CGFloat = 30

    /// As wide as what is seen of the text. Cut off, it ends a bit before the limit.
    func usedWidth(_ text: String, scrolls: Bool) -> CGFloat {
        if fits(text) { return textWidth(text) }
        if scrolls { return width }
        let line = {
            CTLineCreateWithAttributedString(
                NSAttributedString(string: $0, attributes: [.font: font]))
        }
        guard let cut = CTLineCreateTruncatedLine(line(text), width, .end, line("…"))
        else { return width }
        return min(ceil(CTLineGetTypographicBounds(cut, nil, nil, nil)), width)
    }

    func fits(_ text: String) -> Bool { textWidth(text) <= width }

    /// How far text has to move until it looks the same again.
    func lap(_ text: String) -> CGFloat { textWidth(text) + Self.gap }

    /// The system limits animations to 2 seconds, so slow scrolling takes several.
    static func scrollSteps(pill: [String], card: [String]) -> Int {
        let lines = Array(zip([pillTop, pillBottom], pill)) + zip([cardTop, cardBottom], card)
        let laps =
            lines
            .filter { !$0.fits($1) }
            .map { $0.lap($1) }
        return Int(((laps.max() ?? 0) / 80).rounded(.up))
    }

    private func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

struct SavedArtwork: Codable, Hashable {
    /// Name in `SharedArtwork.folder`.
    var file: String
    /// Every other picture is saved mirrored and shown from behind, so that a
    /// new song turns the artwork over.
    var isMirrored: Bool
    /// The artwork's main color; brightness depends on the background.
    var hue: Double
    var saturation: Double
}

/// Live Activities can't use the network, so the app leaves artwork here.
enum SharedArtwork {
    static var folder: URL? {
        guard
            let group = Bundle.main.object(
                forInfoDictionaryKey: "SharedAppGroup") as? String
        else { return nil }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Artwork")
    }
}

enum PlaybackCommand: String {
    case previous, playPause, next, toggleLike
    /// Keeps a click from opening an app.
    case ignore
}

extension Notification.Name {
    static let playbackCommand = Notification.Name("PlaybackCommand")
}

@available(macOS 27.3, *)
struct NowPlayingAttributes: ActivityAttributes {
    typealias ContentState = NowPlayingState
}

/// The system runs this in the app's process, so a notification reaches AppDelegate.
@available(macOS 27.3, *)
struct PlaybackCommandIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Control Playback"
    static let isDiscoverable = false

    @Parameter(title: "Command") var command: String

    init() {}

    init(_ command: PlaybackCommand) {
        self.command = command.rawValue
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .playbackCommand, object: command)
        return .result()
    }
}

// MARK: - Buttons, also used by the popover

/// Like the system's own player: both triangles move on, the front one disappears and
/// a new one appears behind them. Afterwards they look the same as before.
struct SkipStyle: ButtonStyle {
    let isForward: Bool
    var size: CGFloat = 23
    var area: CGFloat = 62

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        ZStack {
            triangle(x: -1, size: isPressed ? 0.05 : 1)
            triangle(x: isPressed ? -1 : 1, size: 1)
            triangle(x: 1, size: isPressed ? 1 : 0.05)
        }
        .animation(.release(isPressed), value: isPressed)
        .scaleEffect(x: isForward ? 1 : -1)
        .frame(width: area, height: area)
        .pressCircle(isPressed)
    }

    private func triangle(x: CGFloat, size scale: CGFloat) -> some View {
        Image(systemName: "play.fill")
            .font(.system(size: size))
            .scaleEffect(scale, anchor: x < 0 ? .leading : .trailing)
            .opacity(scale)
            .offset(x: x * size * 9 / 23)
    }
}

extension Animation {
    /// Pressing only prepares the start, so that short clicks show everything.
    static func release(_ isPressed: Bool) -> Animation {
        isPressed ? .linear(duration: 0.001) : .spring(duration: 0.3, bounce: 0)
    }
}

extension View {
    func pressCircle(_ isPressed: Bool) -> some View {
        background {
            Circle()
                .fill(.primary)
                .opacity(isPressed ? 0.07 : 0)
                .animation(.easeOut(duration: isPressed ? 0.05 : 0.4), value: isPressed)
        }
        .contentShape(.circle)
    }
}
