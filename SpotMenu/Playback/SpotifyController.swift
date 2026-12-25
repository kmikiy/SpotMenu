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

    private static let app = "com.spotify.client"
    private var details: Details?

    /// What stays the same for a whole song, so it's only read once.
    private struct Details {
        let uri, title, artist, album, artworkURL: String
        let duration: Double
    }

    private func currentDetails() -> Details? {
        func text(_ property: String) -> String? {
            PlayerEvent.get(property, ofTrack: true, from: Self.app)?.stringValue
        }
        guard let uri = text("ID  ") else { return nil }
        if let details, details.uri == uri { return details }
        guard let title = text("pnam"), let artist = text("pArt"), let album = text("pAlb"),
            let duration = PlayerEvent.get("pDur", ofTrack: true, from: Self.app)?.doubleValue
        else { return nil }
        let new = Details(
            uri: uri, title: title, artist: artist, album: album,
            artworkURL: text("aUrl") ?? "", duration: duration / 1000)
        // The next song may have started in between, and the cover may come later
        details = new.artworkURL.isEmpty || text("ID  ") != uri ? nil : new
        return new
    }

    func fetchNowPlayingInfo() -> PlaybackInfo? {
        guard let details = currentDetails(),
            let currentTime = PlayerEvent.get("pPos", from: Self.app)?.doubleValue,
            let state = PlayerEvent.get("pPlS", from: Self.app)?.enumCodeValue
        else { return nil }

        let (title, artist, album) = (details.title, details.artist, details.album)
        let (trackURI, totalTime) = (details.uri, details.duration)
        let isPlaying = state == PlayerEvent.code("kPSP")
        let volume = PlayerEvent.get("pVol", from: Self.app).map { Int($0.int32Value) }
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
            imageURL: isLocalFile ? nil : URL(string: details.artworkURL),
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
        PlayerEvent.command(state, "spfy", state == "pause" ? "Paus" : "Play", to: Self.app)
    }

    func skipForward() {
        PlayerEvent.command("next track", "spfy", "Next", to: Self.app)
    }

    func skipBack() {
        PlayerEvent.command("previous track", "spfy", "Prev", to: Self.app)
    }

    func updatePlaybackPosition(to seconds: Double) {
        PlayerEvent.set(
            "pPos", to: NSAppleEventDescriptor(double: seconds.rounded(.down)), in: Self.app)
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
        guard
            let trackURI = PlayerEvent.get("ID  ", ofTrack: true, from: Self.app)?.stringValue
        else { return nil }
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
