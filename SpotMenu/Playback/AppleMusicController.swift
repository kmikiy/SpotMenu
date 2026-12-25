import AppKit
import Foundation
import SwiftUI

class AppleMusicController: MusicPlayerController {
    private var lastArtist: String?
    private var lastTitle: String?
    private var lastImage: NSImage?

    private static let app = "com.apple.Music"

    func fetchNowPlayingInfo() -> PlaybackInfo? {
        func get(_ property: String, ofTrack: Bool = false) -> NSAppleEventDescriptor? {
            PlayerEvent.get(property, ofTrack: ofTrack, from: Self.app)
        }
        guard let title = get("pnam", ofTrack: true)?.stringValue,
            let artist = get("pArt", ofTrack: true)?.stringValue,
            let state = get("pPlS")?.enumCodeValue
        else { return nil }

        if artist != lastArtist || title != lastTitle {
            // As large as the popover needs it; the original can be huge
            lastImage = PlayerEvent.artwork(from: Self.app)
                .flatMap { LiveActivityArtwork.thumbnail(of: $0, size: 600) }
                .map { NSImage(cgImage: $0, size: .zero) }
            lastArtist = artist
            lastTitle = title
        }

        // Radio has no length
        let duration = get("pDur", ofTrack: true)?.doubleValue ?? 0
        return PlaybackInfo(
            artist: artist,
            title: title,
            isPlaying: state == PlayerEvent.code("kPSP"),
            imageURL: nil,
            totalTime: duration > 0 ? duration : 1,
            currentTime: get("pPos")?.doubleValue ?? 0,
            image: lastImage.map { Image(nsImage: $0) },
            isLiked: nil,
            longFormInfo: nil,
            volume: get("pVol").map { Int($0.int32Value) }
        )
    }

    func togglePlayPause() {
        let state = fetchNowPlayingInfo()?.isPlaying == true ? "pause" : "play"
        PlayerEvent.command(state, "hook", state == "pause" ? "Paus" : "Play", to: Self.app)
    }

    func skipForward() {
        PlayerEvent.command("next track", "hook", "Next", to: Self.app)
    }

    func skipBack() {
        PlayerEvent.command("previous track", "hook", "Prev", to: Self.app)
    }

    func updatePlaybackPosition(to seconds: Double) {
        PlayerEvent.set(
            "pPos", to: NSAppleEventDescriptor(double: seconds.rounded(.down)), in: Self.app)
    }

    func openApp() {
        SpotMenu.openApp(bundleIdentifier: "com.apple.Music")
    }

    func setVolume(_ volume: Int) {
        VolumeEventSender.shared.setVolume(
            volume,
            bundleIdentifier: "com.apple.Music"
        )
    }

    func toggleLiked(completion: @escaping () -> Void) {
        print("Apple Music does not support liking tracks (yet).")
        completion()
    }

    func likeTrack(completion: @escaping () -> Void) {
        print("Apple Music does not support liking tracks (yet).")
        completion()
    }

    func unlikeTrack(completion: @escaping () -> Void) {
        print("Apple Music does not support unliking tracks (yet).")
        completion()
    }
}
