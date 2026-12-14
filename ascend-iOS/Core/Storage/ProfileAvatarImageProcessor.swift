import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Core Graphics and ImageIO only: no UIKit view or MainActor work while
/// decoding, applying EXIF orientation, cropping and encoding the photo.
nonisolated enum ProfileAvatarImageProcessor {
    enum AvatarError: Error {
        case invalidImage
    }

    static func prepare(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else {
            throw AvatarError.invalidImage
        }
        try Task.checkCancellation()

        let side = 512
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw AvatarError.invalidImage
        }
        let square = CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(square)
        context.interpolationQuality = .high
        let width = CGFloat(thumbnail.width)
        let height = CGFloat(thumbnail.height)
        let scale = max(square.width / width, square.height / height)
        let size = CGSize(width: width * scale, height: height * scale)
        // Center-crop without stretching. The display view applies the circle.
        context.draw(thumbnail, in: CGRect(
            x: (square.width - size.width) * 0.5,
            y: (square.height - size.height) * 0.5,
            width: size.width, height: size.height
        ))
        try Task.checkCancellation()
        guard let image = context.makeImage(),
              let buffer = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(
                buffer, UTType.jpeg.identifier as CFString, 1, nil
              ) else {
            throw AvatarError.invalidImage
        }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.85
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw AvatarError.invalidImage
        }
        return buffer as Data
    }
}
