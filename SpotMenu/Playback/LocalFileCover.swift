import AVFoundation
import AppKit
import CoreServices

/// Spotify doesn't share the covers of local files, so find the file and read its own.
enum LocalFileCover {
    static func find(
        title: String, artist: String, duration: Double, alsoIn folder: URL?
    ) async -> NSImage? {
        // Sandboxed, these are links in the app's container.
        let folders =
            [.downloadsDirectory, .musicDirectory]
            .flatMap { FileManager.default.urls(for: $0, in: .userDomainMask) }
            .map { $0.resolvingSymlinksInPath() } + [folder].compactMap { $0 }

        for file in files(title: title, artist: artist, duration: duration, in: folders) {
            let asset = AVURLAsset(url: file)
            guard let metadata = try? await asset.load(.commonMetadata) else { continue }
            let covers = AVMetadataItem.metadataItems(
                from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
            for cover in covers {
                if let data = try? await cover.load(.dataValue), let image = NSImage(data: data) {
                    return image
                }
            }
        }
        return nil
    }

    /// Best match first.
    // ponytail: Spotlight only, so folders it doesn't index find nothing. Scan them if asked for.
    private static func files(
        title: String, artist: String, duration: Double, in folders: [URL]
    ) -> [URL] {
        guard let query = MDQueryCreate(nil, query(title: title) as CFString, nil, nil)
        else { return [] }
        MDQuerySetSearchScope(query, folders as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }

        return (0..<MDQueryGetResultCount(query))
            .compactMap { index -> (file: URL, score: Int)? in
                guard let result = MDQueryGetResultAtIndex(query, index) else { return nil }
                let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
                guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String
                else { return nil }
                let score = score(
                    artists: MDItemCopyAttribute(item, kMDItemAuthors) as? [String] ?? [],
                    duration: MDItemCopyAttribute(item, kMDItemDurationSeconds) as? Double,
                    wantedArtist: artist, wantedDuration: duration)
                return score > 0 ? (URL(fileURLWithPath: path), score) : nil
            }
            .sorted { $0.score > $1.score }
            .map(\.file)
    }

    /// Spotify uses the file name as the title of files without one.
    static func query(title: String) -> String {
        let escaped = title.replacingOccurrences(
            of: #"([\\"*?])"#, with: #"\\$1"#, options: .regularExpression)
        return """
            kMDItemContentTypeTree == "public.audiovisual-content" && \
            (kMDItemTitle == "\(escaped)"cd || kMDItemFSName == "\(escaped).*"cd)
            """
    }

    /// 0 is another song with the same title.
    static func score(
        artists: [String], duration: Double?, wantedArtist: String, wantedDuration: Double
    ) -> Int {
        let sameArtist = artists.contains { wantedArtist.localizedCaseInsensitiveContains($0) }
        let sameDuration = duration.map { abs($0 - wantedDuration) < 3 } ?? false
        return (sameArtist ? 1 : 0) + (sameDuration ? 1 : 0)
    }
}
