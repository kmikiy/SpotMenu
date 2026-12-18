import Combine
import Foundation
import SwiftUI

class SpotifyController: MusicPlayerController {
    private var lastTrackID: String?
    private var lastTrackType: String?
    private var lastIsLiked: Bool?
    private var longFormInfoCache =
        LRUCache<String, LongFormInfo>(capacity: 100)
    private var pendingLongFormFetches = Set<String>()
    private var localCover: (key: String, image: Image?)?

    private let preferences: MusicPlayerPreferencesModel
    private var loginObserver: AnyCancellable?

    init(preferences: MusicPlayerPreferencesModel) {
        self.preferences = preferences

        // Ask again whether the current song is liked, not only when the next one starts.
        loginObserver = SpotifyAuthManager.shared.$didAuthenticate.dropFirst().sink {
            [weak self] _ in
            self?.lastTrackID = nil
            NotificationCenter.default.post(name: .trackDetailsDidLoad, object: nil)
        }
    }

    func fetchNowPlayingInfo() -> PlaybackInfo? {
        let script = """
                tell application "Spotify"
                    if it is running then
                        set trackName to name of current track
                        set artistName to artist of current track
                        set albumName to album of current track
                        set artworkUrl to artwork url of current track
                        set durationSec to duration of current track
                        set currentSec to player position
                        set isPlayingState to (player state is playing)
                        set trackId to id of current track
                        set volumeLevel to ""
                        try
                            set volumeLevel to sound volume
                        end try
                        return trackName & "|||SEP|||" & artistName & "|||SEP|||" & artworkUrl & "|||SEP|||" & durationSec & "|||SEP|||" & currentSec & "|||SEP|||" & isPlayingState & "|||SEP|||" & trackId & "|||SEP|||" & albumName & "|||SEP|||" & volumeLevel
                    else
                        return "NOT_RUNNING"
                    end if
                end tell
            """

        guard let output = runAppleScript(script), output != "NOT_RUNNING"
        else {
            return nil
        }

        let parts = output.components(separatedBy: "|||SEP|||")
        guard parts.count == 9 else { return nil }

        let title = parts[0]
        let artist = parts[1]
        let totalTime = (Double(parts[3]) ?? 1000) / 1000.0
        let currentTime =
            Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let isPlaying =
            parts[5].trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        let trackURI = parts[6].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = parts[7]
        let volume = Int(
            parts[8].trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let trackComponents = trackURI.components(separatedBy: ":")
        let trackID = trackComponents.last
        let trackType = trackComponents.count > 1 ? trackComponents[1] : nil
        let longFormKind: LongFormKind?
        switch trackType {
        case "chapter": longFormKind = .audiobook
        case "episode": longFormKind = .podcastEpisode
        default: longFormKind = nil
        }
        let isTrack = trackType == "track"
        let isLocalFile = trackType == "local"
        lastTrackType = trackType

        var isLikedResult: Bool? = lastIsLiked
        var longFormInfo: LongFormInfo? = nil

        if !isTrack {
            isLikedResult = nil
            lastIsLiked = nil
        }

        if longFormKind != nil, let trackID, let longFormKind {
            let cacheKey = "\(trackType ?? "unknown")|\(trackID)"
            if let cached = longFormInfoCache[cacheKey] {
                longFormInfo = cached
            } else {
                // Return fallback immediately, fetch API data in background
                longFormInfo = makeFallbackLongFormInfo(
                    kind: longFormKind,
                    chapterTitle: title,
                    fallbackAlbum: album,
                    fallbackArtist: artist
                )
                fetchLongFormInfoAsync(
                    cacheKey: cacheKey,
                    id: trackID,
                    kind: longFormKind,
                    chapterTitle: title,
                    fallbackAlbum: album,
                    fallbackArtist: artist
                )
            }
        }

        if let trackID = trackID, trackID != lastTrackID, isTrack {
            lastTrackID = trackID
            lastIsLiked = nil
            isLikedResult = nil

            // Show the new song without waiting for the answer
            SpotifyAuthManager.shared.checkIfTrackIsLiked(trackID: trackID) {
                isLiked in
                DispatchQueue.main.async {
                    // The song, or the user's choice, may have changed meanwhile
                    guard trackID == self.lastTrackID, self.lastIsLiked == nil
                    else { return }
                    self.lastIsLiked = isLiked
                    NotificationCenter.default.post(
                        name: .trackDetailsDidLoad, object: nil)
                }
            }
        }

        return PlaybackInfo(
            artist: artist,
            title: title,
            isPlaying: isPlaying,
            // Spotify answers "missing value" for local files, which makes a valid URL.
            imageURL: isLocalFile ? nil : URL(string: parts[2]),
            totalTime: totalTime,
            currentTime: min(currentTime, totalTime),
            image: isLocalFile
                ? cover(ofLocalFile: trackURI, title: title, artist: artist, duration: totalTime)
                : nil,
            isLiked: isLikedResult,
            longFormInfo: longFormInfo,
            volume: volume
        )
    }

    /// nil while it's being looked for, and when there is none.
    private func cover(
        ofLocalFile uri: String, title: String, artist: String, duration: Double
    ) -> Image? {
        let folder = preferences.localFilesFolder
        let key = uri + (folder?.path ?? "")
        if localCover?.key != key {
            localCover = (key, nil)
            Task.detached {
                let cover = await LocalFileCover.find(
                    title: title, artist: artist, duration: duration, alsoIn: folder)
                await MainActor.run {
                    guard let cover, self.localCover?.key == key else { return }
                    self.localCover?.image = Image(nsImage: cover)
                    NotificationCenter.default.post(name: .trackDetailsDidLoad, object: nil)
                }
            }
        }
        return localCover?.image
    }

    func togglePlayPause() {
        let state = fetchNowPlayingInfo()?.isPlaying == true ? "pause" : "play"
        _ = runAppleScript("tell application \"Spotify\" to \(state)")
    }

    func skipForward() {
        _ = runAppleScript("tell application \"Spotify\" to next track")
    }

    func skipBack() {
        _ = runAppleScript("tell application \"Spotify\" to previous track")
    }

    func updatePlaybackPosition(to seconds: Double) {
        _ = runAppleScript(
            "tell application \"Spotify\" to set player position to \(Int(seconds))"
        )
    }

    func openApp() {
        SpotMenu.openApp(bundleIdentifier: "com.spotify.client")
    }

    func setVolume(_ volume: Int) {
        VolumeEventSender.shared.setVolume(
            volume,
            bundleIdentifier: "com.spotify.client"
        )
    }

    func toggleLiked(completion: @escaping () -> Void) {
        changeLiked(to: nil, completion: completion)
    }

    func likeTrack(completion: @escaping () -> Void) {
        changeLiked(to: true, completion: completion)
    }

    func unlikeTrack(completion: @escaping () -> Void) {
        changeLiked(to: false, completion: completion)
    }

    /// Nil means the opposite of what Spotify says. Only for when we don't know, as its
    /// answer can be outdated for a while after a change.
    /// Calls `completion` on the main thread when Spotify has answered.
    private func changeLiked(to target: Bool?, completion: @escaping () -> Void) {
        guard let trackID = getCurrentTrackID(), lastTrackType == "track"
        else { return completion() }

        /// The login window also says why Spotify refused.
        func fail() {
            DispatchQueue.main.async {
                LoginWindowManager.showLoginWindow(with: self.preferences)
                completion()
            }
        }

        let spotify = SpotifyAuthManager.shared
        func send(_ wanted: Bool) {
            let request = wanted ? spotify.addTrackToLiked : spotify.removeTrackFromLiked
            request(trackID) { succeeded in
                guard succeeded else { return fail() }
                DispatchQueue.main.async {
                    // The song may have changed in the meantime
                    if trackID == self.lastTrackID { self.lastIsLiked = wanted }
                    completion()
                }
            }
        }

        if let target { return send(target) }
        spotify.checkIfTrackIsLiked(trackID: trackID) { isLiked in
            guard let isLiked else { return fail() }
            send(!isLiked)
        }
    }

    private func getCurrentTrackID() -> String? {
        let script = """
                tell application "Spotify"
                    if it is running then
                        return id of current track
                    else
                        return "NOT_RUNNING"
                    end if
                end tell
            """
        guard let trackURI = runAppleScript(script),
            trackURI != "NOT_RUNNING"
        else {
            return nil
        }
        let components = trackURI.components(separatedBy: ":")
        lastTrackType = components.count > 1 ? components[1] : nil
        guard let trackID = components.last else { return nil }
        return trackID
    }

    private func makeFallbackLongFormInfo(
        kind: LongFormKind,
        chapterTitle: String,
        fallbackAlbum: String,
        fallbackArtist: String
    ) -> LongFormInfo {
        let authors =
            fallbackArtist.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty }
        return LongFormInfo(
            kind: kind,
            title: fallbackAlbum.isEmpty ? chapterTitle : fallbackAlbum,
            authors: authors,
            segmentTitle: chapterTitle
        )
    }

    private func fetchLongFormInfoAsync(
        cacheKey: String,
        id: String,
        kind: LongFormKind,
        chapterTitle: String,
        fallbackAlbum: String,
        fallbackArtist: String
    ) {
        // Avoid duplicate fetches for the same track
        guard !pendingLongFormFetches.contains(cacheKey) else { return }
        pendingLongFormFetches.insert(cacheKey)

        SpotifyAuthManager.shared.getAccessToken { [weak self] token in
            guard let self = self,
                let token = token,
                let url = self.makeLongFormURL(id: id, kind: kind)
            else {
                self?.pendingLongFormFetches.remove(cacheKey)
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(
                "Bearer \(token)",
                forHTTPHeaderField: "Authorization"
            )

            URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
                defer { self?.pendingLongFormFetches.remove(cacheKey) }

                guard let self = self, let data = data, error == nil else { return }

                do {
                    let decoder = JSONDecoder()
                    decoder.keyDecodingStrategy = .convertFromSnakeCase
                    var fetchedInfo: LongFormInfo?

                    if kind == .audiobook {
                        let chapter = try decoder.decode(
                            SpotifyChapter.self,
                            from: data
                        )

                        if let audiobook = chapter.audiobook {
                            let authors =
                                audiobook.authors?.map { $0.name }.filter {
                                    !$0.isEmpty
                                } ?? []
                            fetchedInfo = LongFormInfo(
                                kind: .audiobook,
                                title: audiobook.name,
                                authors: authors,
                                segmentTitle: chapter.name.isEmpty
                                    ? chapterTitle : chapter.name
                            )
                        }
                    } else if kind == .podcastEpisode {
                        let episode = try decoder.decode(
                            SpotifyEpisode.self,
                            from: data
                        )
                        if let show = episode.show {
                            let authors = [show.publisher].compactMap { $0 }
                            fetchedInfo = LongFormInfo(
                                kind: .podcastEpisode,
                                title: show.name,
                                authors: authors,
                                segmentTitle: episode.name.isEmpty
                                    ? chapterTitle : episode.name
                            )
                        }
                    }

                    if let info = fetchedInfo {
                        self.longFormInfoCache[cacheKey] = info
                    }
                } catch {
                    // Ignore decoding failures, fallback metadata is already shown
                }
            }.resume()
        }
    }

    private func makeLongFormURL(id: String, kind: LongFormKind) -> URL? {
        switch kind {
        case .audiobook:
            return URL(
                string:
                    "https://api.spotify.com/v1/chapters/\(id)?market=from_token"
            )
        case .podcastEpisode:
            return URL(
                string:
                    "https://api.spotify.com/v1/episodes/\(id)?market=from_token"
            )
        }
    }

}

private final class LRUCache<Key: Hashable, Value> {
    private let capacity: Int
    private var values: [Key: Value] = [:]
    private var order: [Key] = []

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    subscript(key: Key) -> Value? {
        get { value(for: key) }
        set {
            if let value = newValue {
                setValue(value, for: key)
            } else {
                removeValue(for: key)
            }
        }
    }

    private func value(for key: Key) -> Value? {
        guard let value = values[key] else { return nil }
        touch(key)
        return value
    }

    private func setValue(_ value: Value, for key: Key) {
        values[key] = value
        touch(key)
        trimToCapacity()
    }

    private func removeValue(for key: Key) {
        values.removeValue(forKey: key)
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
    }

    private func touch(_ key: Key) {
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        order.append(key)
    }

    private func trimToCapacity() {
        while values.count > capacity, !order.isEmpty {
            let lruKey = order.removeFirst()
            values.removeValue(forKey: lruKey)
        }
    }
}

private struct SpotifyChapter: Decodable {
    let name: String
    let audiobook: SpotifySimplifiedAudiobook?
}

private struct SpotifyEpisode: Decodable {
    let name: String
    let show: SpotifyShow?
}

private struct SpotifyShow: Decodable {
    let name: String
    let publisher: String?
}

private struct SpotifySimplifiedAudiobook: Decodable {
    let name: String
    let authors: [SpotifyAuthor]?
}

private struct SpotifyAuthor: Decodable {
    let name: String
}
