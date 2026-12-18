import Combine
import Foundation
import SwiftUI

enum MenuBarFontWeight: String, CaseIterable {
    case ultraLight = "ultraLight"
    case thin = "thin"
    case light = "light"
    case regular = "regular"
    case medium = "medium"
    case semibold = "semibold"
    case bold = "bold"
    case heavy = "heavy"
    case black = "black"

    var fontWeight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

class MenuBarPreferencesModel: ObservableObject {
    @Published var useLiveActivity: Bool {
        didSet {
            UserDefaults.standard.set(
                useLiveActivity,
                forKey: "menuBar.useLiveActivity"
            )
        }
    }
    @Published var animateWaveform: Bool {
        didSet {
            UserDefaults.standard.set(
                animateWaveform,
                forKey: "menuBar.animateWaveform"
            )
        }
    }
    @Published var animateCardWaveform: Bool {
        didSet {
            UserDefaults.standard.set(animateCardWaveform, forKey: "menuBar.animateCardWaveform")
        }
    }
    @Published var showLiveActivityArtwork: Bool {
        didSet {
            UserDefaults.standard.set(showLiveActivityArtwork, forKey: "menuBar.showLiveActivityArtwork")
        }
    }
    @Published var showLiveActivityWaveform: Bool {
        didSet {
            UserDefaults.standard.set(showLiveActivityWaveform, forKey: "menuBar.showLiveActivityWaveform")
        }
    }
    /// Applies to both the menu bar item and the Live Activity. The key predates the item.
    @Published var hideWhenNotPlaying: Bool {
        didSet {
            UserDefaults.standard.set(hideWhenNotPlaying, forKey: "menuBar.hideLiveActivityWhenPaused")
        }
    }
    @Published var scrollLongCardText: Bool {
        didSet {
            UserDefaults.standard.set(scrollLongCardText, forKey: "menuBar.scrollLongCardText")
        }
    }
    @Published var scrollLongText: Bool {
        didSet {
            UserDefaults.standard.set(
                scrollLongText,
                forKey: "menuBar.scrollLongText"
            )
        }
    }
    @Published var showArtist: Bool {
        didSet {
            UserDefaults.standard.set(showArtist, forKey: "menuBar.showArtist")
        }
    }
    @Published var showTitle: Bool {
        didSet {
            UserDefaults.standard.set(showTitle, forKey: "menuBar.showTitle")
        }
    }
    @Published var showIsPlayingIcon: Bool {
        didSet {
            UserDefaults.standard.set(
                showIsPlayingIcon,
                forKey: "menuBar.showIsPlayingIcon"
            )
        }
    }
    @Published var showIsLikedIcon: Bool {
        didSet {
            UserDefaults.standard.set(
                showIsLikedIcon,
                forKey: "menuBar.showIsLikedIcon"
            )
        }
    }
    @Published var showAppIcon: Bool {
        didSet {
            UserDefaults.standard.set(
                showAppIcon,
                forKey: "menuBar.showAppIcon"
            )
        }
    }
    @Published var compactView: Bool {
        didSet {
            UserDefaults.standard.set(
                compactView,
                forKey: "menuBar.compactView"
            )
        }
    }
    @Published var maxStatusItemWidth: CGFloat {
        didSet {
            UserDefaults.standard.set(
                maxStatusItemWidth,
                forKey: "menuBar.maxStatusItemWidth"
            )
        }
    }
    @Published var hideArtistWhenPaused: Bool {
        didSet {
            UserDefaults.standard.set(
                hideArtistWhenPaused,
                forKey: "menuBar.hideArtistWhenPaused"
            )
        }
    }
    @Published var hideTitleWhenPaused: Bool {
        didSet {
            UserDefaults.standard.set(
                hideTitleWhenPaused,
                forKey: "menuBar.hideTitleWhenPaused"
            )
        }
    }
    @Published var fontWeightCompactTop: MenuBarFontWeight {
        didSet {
            UserDefaults.standard.set(
                fontWeightCompactTop.rawValue,
                forKey: "menuBar.fontWeightCompactTop"
            )
        }
    }
    @Published var fontWeightCompactBottom: MenuBarFontWeight {
        didSet {
            UserDefaults.standard.set(
                fontWeightCompactBottom.rawValue,
                forKey: "menuBar.fontWeightCompactBottom"
            )
        }
    }
    @Published var fontWeightNormal: MenuBarFontWeight {
        didSet {
            UserDefaults.standard.set(
                fontWeightNormal.rawValue,
                forKey: "menuBar.fontWeightNormal"
            )
        }
    }

    /// The stored choice, but only where the system supports it.
    var showsLiveActivity: Bool {
        if #available(macOS 27.3, *) { return useLiveActivity }
        return false
    }

    var isTextVisible: Bool {
        return showArtist || showTitle
    }

    init() {
        let defaults = UserDefaults.standard

        useLiveActivity = defaults.bool(forKey: "menuBar.useLiveActivity")
        animateWaveform =
            defaults.object(forKey: "menuBar.animateWaveform") as? Bool ?? true
        scrollLongText = defaults.bool(forKey: "menuBar.scrollLongText")
        animateCardWaveform =
            defaults.object(forKey: "menuBar.animateCardWaveform") as? Bool ?? true
        scrollLongCardText =
            defaults.object(forKey: "menuBar.scrollLongCardText") as? Bool ?? true
        showLiveActivityArtwork =
            defaults.object(forKey: "menuBar.showLiveActivityArtwork") as? Bool ?? true
        showLiveActivityWaveform =
            defaults.object(forKey: "menuBar.showLiveActivityWaveform") as? Bool ?? true
        hideWhenNotPlaying = defaults.bool(
            forKey: "menuBar.hideLiveActivityWhenPaused")
        showArtist =
            defaults.object(forKey: "menuBar.showArtist") as? Bool ?? true
        showTitle =
            defaults.object(forKey: "menuBar.showTitle") as? Bool ?? true
        showIsPlayingIcon =
            defaults.object(forKey: "menuBar.showIsPlayingIcon") as? Bool
            ?? true
        showIsLikedIcon =
            defaults.object(forKey: "menuBar.showIsLikedIcon") as? Bool
            ?? true
        showAppIcon =
            defaults.object(forKey: "menuBar.showAppIcon") as? Bool ?? true
        compactView =
            defaults.object(forKey: "menuBar.compactView") as? Bool ?? true
        maxStatusItemWidth =
            defaults.object(forKey: "menuBar.maxStatusItemWidth") as? CGFloat
            ?? 150
        hideArtistWhenPaused =
            defaults.object(forKey: "menuBar.hideArtistWhenPaused") as? Bool
            ?? false
        hideTitleWhenPaused =
            defaults.object(forKey: "menuBar.hideTitleWhenPaused") as? Bool
            ?? false

        fontWeightCompactTop = MenuBarFontWeight(
            rawValue: defaults.string(forKey: "menuBar.fontWeightCompactTop") ?? "medium"
        ) ?? .medium
        fontWeightCompactBottom = MenuBarFontWeight(
            rawValue: defaults.string(forKey: "menuBar.fontWeightCompactBottom") ?? "medium"
        ) ?? .medium
        fontWeightNormal = MenuBarFontWeight(
            rawValue: defaults.string(forKey: "menuBar.fontWeightNormal") ?? "medium"
        ) ?? .medium
    }
}
