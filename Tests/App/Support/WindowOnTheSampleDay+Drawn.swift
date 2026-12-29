// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// The main window as the tests see it drawn, right of the sidebar. It is drawn into an image and shown to nobody.
extension WindowOnTheSampleDay {
    /// The pixels of the strip with the title and the toolbar, its hairline with it, and of the page under it.
    struct Drawn {
        let strip: Data
        let page: Data
    }

    /// Draws the window as it stands now, its title and toolbar too.
    func drawn() throws -> Drawn {
        // The view that AppKit puts around the content, which has the title in it.
        let whole = try #require(window.contentView?.superview)
        let bitmap = try #require(whole.bitmapImageRepForCachingDisplay(in: whole.bounds))
        whole.cacheDisplay(in: whole.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.width) / whole.bounds.width
        let area = try #require(parts["detail"])
        let line = area.minY + 1
        func pixels(from top: CGFloat, to bottom: CGFloat) throws -> Data {
            let part = CGRect(x: area.minX, y: top, width: area.width, height: bottom - top)
                .applying(CGAffineTransform(scaleX: scale, y: scale))
            let cut = try #require(image.cropping(to: part))
            return try #require(NSBitmapImageRep(cgImage: cut).tiffRepresentation)
        }
        return try Drawn(strip: pixels(from: 0, to: line), page: pixels(from: line, to: area.maxY))
    }
}
