// SPDX-License-Identifier: Apache-2.0

import AppKit
import ImageIO
import UniformTypeIdentifiers

enum BitmapError: Error, CustomStringConvertible {
    case context
    case image
    case write(String)

    var description: String {
        switch self {
        case .context: "could not create a bitmap context"
        case .image: "could not make an image from the bitmap"
        case let .write(name): "could not write \(name)"
        }
    }
}

/// Offscreen sRGB bitmaps, drawn in points with the y axis pointing down.
enum Bitmap {
    static func make(width: CGFloat, height: CGFloat, scale: CGFloat, draw: (CGContext) -> Void) throws -> CGImage {
        let pixelsWide = Int((width * scale).rounded(.up))
        let pixelsHigh = Int((height * scale).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: pixelsWide,
                  height: pixelsHigh,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw BitmapError.context }
        context.translateBy(x: 0, y: CGFloat(pixelsHigh))
        context.scaleBy(x: scale, y: -scale)

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw(context)
        NSGraphicsContext.current = previous

        guard let image = context.makeImage() else { throw BitmapError.image }
        return image
    }

    /// Nearest-neighbor enlargement, so every device pixel shows as a square block.
    static func enlarge(_ image: CGImage, by factor: Int) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: image.width * factor,
                  height: image.height * factor,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw BitmapError.context }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width * factor, height: image.height * factor))
        guard let result = context.makeImage() else { throw BitmapError.image }
        return result
    }

    /// Images stacked top to bottom, left-aligned, with transparent gaps.
    static func stack(_ images: [CGImage], gap: Int) throws -> CGImage {
        let width = images.map(\.width).max() ?? 1
        let height = images.map(\.height).reduce(0, +) + gap * max(images.count - 1, 0)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw BitmapError.context }
        var top = 0
        for image in images {
            // Core Graphics puts the origin at the bottom left.
            let rect = CGRect(x: 0, y: height - top - image.height, width: image.width, height: image.height)
            context.draw(image, in: rect)
            top += image.height + gap
        }
        guard let result = context.makeImage() else { throw BitmapError.image }
        return result
    }

    /// Writes a PNG with its pixel density recorded, so viewers show a 2× file at point size.
    static func writePNG(_ image: CGImage, to url: URL, scale: CGFloat) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw BitmapError.write(url.lastPathComponent)
        }
        let dpi = 72 * scale
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw BitmapError.write(url.lastPathComponent) }
    }
}
