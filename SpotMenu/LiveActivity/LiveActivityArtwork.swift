import AppKit
import SwiftUI

/// Saves the current artwork where the Live Activity can read it.
@MainActor
final class LiveActivityArtwork {
    private var track: String?
    private var saved: SavedArtwork?
    private var loadingUntil = Date.distantPast

    /// Worth waiting for: macOS needs half a second to draw an update, and shows
    /// nothing if the next one arrives before that.
    var isLoading: Bool { Date() < loadingUntil }

    /// The previous song's until the new one is ready; ask again on the next
    /// update. Every song gets its own name, which makes the artwork flip.
    func artwork(for model: PlaybackModel) -> SavedArtwork? {
        let track =
            "\(model.artist)|\(model.title)|\(model.imageURL?.absoluteString ?? "")|\(model.image != nil)"
        if track != self.track {
            self.track = track
            loadingUntil = Date().addingTimeInterval(0.5)
            let (url, image) = (model.imageURL, model.image)
            let mirrored = saved?.isMirrored == false
            Task {
                let new = await Self.save(url: url, image: image, mirrored: mirrored)
                guard track == self.track else { return }
                saved = new
                // Only now: an older download that finishes later would delete the new file.
                if let folder = SharedArtwork.folder,
                    let files = try? FileManager.default.contentsOfDirectory(
                        at: folder, includingPropertiesForKeys: nil)
                {
                    for file in files where file.lastPathComponent != new?.file {
                        try? FileManager.default.removeItem(at: file)
                    }
                }
                loadingUntil = .distantPast
                NotificationCenter.default.post(name: .contentModelDidUpdate, object: nil)
            }
        }
        return saved
    }

    private static func save(url: URL?, image: Image?, mirrored: Bool) async -> SavedArtwork? {
        guard let folder = SharedArtwork.folder else { return nil }
        var artwork: CGImage?
        if let url, let (data, _) = try? await URLSession.shared.data(from: url) {
            // Larger, for covers that aren't square
            artwork = thumbnail(of: data, size: side * 2)
        }
        if artwork == nil, let image {
            artwork = ImageRenderer(
                content: image.resizable().scaledToFill().frame(width: side, height: side)
            ).cgImage
        }
        guard let artwork, let bitmap = square(artwork, mirrored: mirrored),
            let png = NSBitmapImageRep(cgImage: bitmap)
                .representation(using: .png, properties: [:])
        else { return nil }

        let files = FileManager.default
        let name = UUID().uuidString + ".png"
        do {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent(name))
            let (hue, saturation) = mainColor(of: bitmap)
            return SavedArtwork(
                file: name, isMirrored: mirrored, hue: hue, saturation: saturation)
        } catch {
            print("Could not save artwork: \(error)")
            return nil
        }
    }

    /// In pixels. macOS may refuse an activity whose images are larger than it is.
    private nonisolated static let side: CGFloat = 112

    /// Never decodes the whole picture.
    nonisolated static func thumbnail(of data: Data, size: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary)
    }

    /// The middle of the image.
    nonisolated static func square(_ image: CGImage, mirrored: Bool) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        if mirrored {
            context.translateBy(x: side, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        let (width, height) = (CGFloat(image.width), CGFloat(image.height))
        let scale = side / min(width, height)
        context.draw(
            image,
            in: CGRect(
                x: (side - width * scale) / 2, y: (side - height * scale) / 2,
                width: width * scale, height: height * scale))
        return context.makeImage()
    }

    /// The average color, where colorful pixels count more. A plain average
    /// turns most artwork gray.
    nonisolated static func mainColor(of image: CGImage) -> (hue: Double, saturation: Double) {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        var sum = SIMD3<Double>()
        var total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let weight = color.max() - color.min() + 0.01
            sum += color * weight
            total += weight
        }
        sum /= total
        let average = NSColor(deviceRed: sum.x, green: sum.y, blue: sum.z, alpha: 1)
        return (average.hueComponent, average.saturationComponent)
    }
}
