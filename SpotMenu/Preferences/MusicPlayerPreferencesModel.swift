import Combine
import Foundation

class MusicPlayerPreferencesModel: ObservableObject {
    @Published var preferredMusicApp: PreferredPlayer {
        didSet {
            UserDefaults.standard.set(
                preferredMusicApp.rawValue,
                forKey: "musicPlayer.preferredMusicApp"
            )
        }
    }

    @Published var likingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(
                likingEnabled,
                forKey: "musicPlayer.likingEnabled"
            )
        }
    }

    @Published var spotifyClientID: String? {
        didSet {
            UserDefaults.standard.set(
                spotifyClientID,
                forKey: "spotify.clientID"
            )
            if spotifyClientID != oldValue { SpotifyAuthManager.shared.logOut() }
        }
    }

    @Published var longFormTitleStyle: LongFormTitleStyle {
        didSet {
            UserDefaults.standard.set(
                longFormTitleStyle.rawValue,
                forKey: "spotify.longFormTitleStyle"
            )
        }
    }

    /// In the menu bar, the popover and the Live Activity.
    @Published var showTitleFirst: Bool {
        didSet {
            UserDefaults.standard.set(showTitleFirst, forKey: "musicPlayer.showTitleFirst")
        }
    }

    /// The media keys control the player here, whatever else is playing.
    @Published var overridesMediaKeys: Bool {
        didSet {
            UserDefaults.standard.set(
                overridesMediaKeys, forKey: "musicPlayer.overridesMediaKeys")
        }
    }

    /// Searched for the covers of local files, besides Downloads and Music.
    @Published var localFilesFolder: URL? {
        didSet {
            _ = localFilesFolder?.startAccessingSecurityScopedResource()
            // The sandbox only lets us back in after a restart with a bookmark.
            UserDefaults.standard.set(
                try? localFilesFolder?.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]),
                forKey: "spotify.localFilesFolder"
            )
        }
    }

    init() {
        let defaults = UserDefaults.standard

        if let bookmark = defaults.data(forKey: "spotify.localFilesFolder") {
            var isStale = false
            let folder = try? URL(
                resolvingBookmarkData: bookmark, options: .withSecurityScope,
                bookmarkDataIsStale: &isStale)
            _ = folder?.startAccessingSecurityScopedResource()
            localFilesFolder = folder
        }

        if let rawValue = defaults.string(
            forKey: "musicPlayer.preferredMusicApp"
        ),
            let app = PreferredPlayer(rawValue: rawValue)
        {
            preferredMusicApp = app
        } else {
            preferredMusicApp = .automatic
        }

        likingEnabled =
            defaults.object(forKey: "musicPlayer.likingEnabled") as? Bool ?? true

        spotifyClientID = defaults.string(forKey: "spotify.clientID")
        overridesMediaKeys = defaults.bool(forKey: "musicPlayer.overridesMediaKeys")
        showTitleFirst =
            defaults.object(forKey: "musicPlayer.showTitleFirst") as? Bool ?? true

        if let storedRaw = defaults.string(
            forKey: "spotify.longFormTitleStyle"
        ), let storedStyle = LongFormTitleStyle(rawValue: storedRaw) {
            longFormTitleStyle = storedStyle
        } else if let legacyAppend =
            defaults.object(
                forKey: "spotify.showAudiobookChapterInTitle"
            ) as? Bool
        {
            longFormTitleStyle =
                legacyAppend ? .titleAndSegment : .titleOnly
        } else {
            longFormTitleStyle = .titleOnly
        }
    }
}
