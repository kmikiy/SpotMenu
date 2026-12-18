import Combine
import Foundation
import SwiftUI

class PlaybackAppearancePreferencesModel: ObservableObject {
    @Published var hoverTintColor: NSColor {
        didSet {
            if let data = try? NSKeyedArchiver.archivedData(
                withRootObject: hoverTintColor,
                requiringSecureCoding: false
            ) {
                UserDefaults.standard.set(
                    data,
                    forKey: "playback.hoverTintColor"
                )
            }
        }
    }

    @Published var blurIntensity: Double {
        didSet {
            UserDefaults.standard.set(
                blurIntensity,
                forKey: "playback.blurIntensity"
            )
        }
    }

    @Published var foregroundColor: ForegroundColorOption {
        didSet {
            UserDefaults.standard.set(
                foregroundColor.rawValue,
                forKey: "playback.foregroundColor"
            )
        }
    }

    @Published var hoverTintOpacity: Double {
        didSet {
            UserDefaults.standard.set(
                hoverTintOpacity,
                forKey: "playback.hoverTintOpacity"
            )
        }
    }

    @Published var likingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(
                likingEnabled,
                forKey: "playback.likingEnabled"
            )
        }
    }

    @Published var showVolumeControl: Bool {
        didSet {
            UserDefaults.standard.set(
                showVolumeControl,
                forKey: "playback.showVolumeControl"
            )
        }
    }

    @Published var design: Design {
        didSet { UserDefaults.standard.set(design.rawValue, forKey: "playback.design") }
    }

    @Published var panelPosition: PanelPosition {
        didSet { UserDefaults.standard.set(panelPosition.rawValue, forKey: "playback.panelPosition") }
    }

    /// Where the Liquid Glass panel is on the cover.
    enum PanelPosition: Int {
        case top, middle, bottom

        /// From the top. The cover is 300 pt high, the panel with its margins 160.
        var offset: CGFloat { CGFloat(rawValue) * 70 }

        static func nearest(to offset: CGFloat) -> Self {
            Self(rawValue: Int((min(max(offset, 0), 140) / 70).rounded()))!
        }
    }

    static var hasLiquidGlass: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    var usesLiquidGlass: Bool { Self.hasLiquidGlass && design == .liquidGlass }

    enum Design: String, CaseIterable, Identifiable {
        case original = "Original"
        case liquidGlass = "Liquid Glass"
        var id: String { rawValue }
    }

    enum ForegroundColorOption: String, CaseIterable, Identifiable {
        case white, black
        var id: String { rawValue }
        var color: Color {
            self == .white ? .white : .black
        }
    }

    init() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: "playback.hoverTintColor"),
            let color = try? NSKeyedUnarchiver.unarchivedObject(
                ofClass: NSColor.self,
                from: data
            )
        {
            hoverTintColor = color
        } else {
            hoverTintColor = .systemBlue
        }

        blurIntensity =
            defaults.object(forKey: "playback.blurIntensity") as? Double ?? 0.5

        if let rawValue = defaults.string(forKey: "playback.foregroundColor"),
            let fg = ForegroundColorOption(rawValue: rawValue)
        {
            foregroundColor = fg
        } else {
            foregroundColor = .white
        }

        hoverTintOpacity =
            defaults.object(forKey: "playback.hoverTintOpacity") as? Double
            ?? 0.3
        likingEnabled =
            defaults.object(forKey: "playback.likingEnabled") as? Bool ?? true
        showVolumeControl =
            defaults.object(forKey: "playback.showVolumeControl") as? Bool ?? true
        design =
            defaults.string(forKey: "playback.design").flatMap(Design.init) ?? .liquidGlass
        panelPosition =
            (defaults.object(forKey: "playback.panelPosition") as? Int)
            .flatMap(PanelPosition.init) ?? .bottom
    }
}
