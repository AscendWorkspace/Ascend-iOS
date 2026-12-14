import Foundation
import ImageIO
import UIKit

/// Stores only the committed avatar. The profile view keeps edits in memory.
enum ProfileAvatarStore {
    struct PreparedAvatar {
        let image: UIImage
        let data: Data
    }

    enum AvatarError: Error {
        case invalidImage
    }

    static func load() -> UIImage? {
        guard let url = try? avatarURL() else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    static func save(_ data: Data) throws {
        let url = try avatarURL(create: true)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: url, options: .atomic)
    }

    static func prepare(_ data: Data) throws -> PreparedAvatar {
        // Downsample before decoding a large camera photo, applying its EXIF orientation.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else {
            throw AvatarError.invalidImage
        }

        // Center-crop to a square, keeping the original aspect ratio (no stretching).
        let image = UIImage(cgImage: thumbnail)
        let side: CGFloat = 512
        let scale = max(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let frame = CGRect(
            x: (side - size.width) * 0.5,
            y: (side - size.height) * 0.5,
            width: size.width,
            height: size.height
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let output = renderer.image { context in
            context.cgContext.setFillColor(UIColor.white.cgColor)
            context.cgContext.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: frame)
        }
        guard let jpeg = output.jpegData(compressionQuality: 0.85) else {
            throw AvatarError.invalidImage
        }
        // The circle is a display mask, not a distortion of the stored photo.
        return PreparedAvatar(image: output, data: jpeg)
    }

    private static func avatarURL(create: Bool = false) throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: create
        )
        .appendingPathComponent("Profile", isDirectory: true)
        .appendingPathComponent("avatar.jpg")
    }
}
