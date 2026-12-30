// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// Glance in its chrome, measured against the frames A3 and A5 and the design system (§6), in light and dark, and
/// with Increase Contrast and Reduce Transparency (docs/engineering/views.md §6.4).
///
/// From the frames and tokens: Glance is 360 wide (`size-popover`) with a 6 pt rim and `radius-xl` (16) corners; the
/// solid content inside is 348 wide with 10 pt corners (16 − 6), with a 1 pt `line` around it (`.pop > .in`). With
/// Increase Contrast or Reduce Transparency the rim is opaque `surface-0` and Glance gains a 1 pt `line-strong`
/// outline (tokens.json, `increaseContrast.rules`). The glass is the system's: a render here draws it over nothing
/// (`HostedProcess`), so how it looks in the panel is a **Verify** item. Corners are checked against the shapes' own
/// paths, pixel by pixel along the diagonal, so a radius that changes fails here.
@MainActor
struct GlanceChromeTests {
    /// Glance as the app shows it in M1: the header, the strip and the footer with "Open 16x Sight" in the chrome.
    static func inApp() -> some View {
        GlancePreviewContent.inApp()
    }

    /// Its height: the rim, the header, the strip and the footer with a hairline between each (6 + 56 + 1 + 76 + 1 +
    /// 44 + 6).
    static let inAppHeight: CGFloat = 190

    /// A row through the middle of the strip, in pixels at 2×: 100 pt down, inside the first tile's padding.
    static let stripRow = 200

    // MARK: Sizes

    @Test func `the window's numbers are the frames'`() {
        #expect(GlanceWindow.width == 360)
        #expect(GlanceWindow.rim == 6)
        #expect(GlanceWindow.cornerRadius == 16)
        #expect(GlanceWindow.gapBelowItem == 6)
        #expect(GlanceWindow.accessibilityLabel == "Glance")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `in M1 Glance is the rim around the header, the strip and the footer`(scheme: ColorScheme) {
        let rects = Self.rects(of: Self.inApp(), scheme: scheme)
        expectRect(rects, "chrome", left: 0, top: 0, width: 360, height: Self.inAppHeight)
        expectRect(rects, "chrome.content", left: 6, top: 6, width: 348, height: Self.inAppHeight - 12)
        expectRect(rects, "header", left: 6, top: 6, width: 348, height: 56)
        expectRect(rects, "header.meter", left: 18, top: 18, width: 32, height: 32)
        expectRect(rects, "strip", left: 6, top: 63, width: 348, height: 76)
        // "Open 16x Sight" opens the main window (M1-13), at the footer's right, 8 in (A5).
        expectRect(rects, "footer", left: 6, top: 140, width: 348, height: 44)
        expectRect(rects, "footer.openApp", top: 148, height: 28, right: 6 + 340, tolerance: 1)
        // Nothing that has nothing to do: no first-run block and no "Pause agents".
        for absent in ["middle", "card.turnOn", "footer.pauseAgents"] {
            #expect(rects[absent] == nil, "\(absent) is drawn")
        }
        #expect(Self.size(of: Self.inApp(), scheme: scheme) == CGSize(width: 360, height: Self.inAppHeight))
    }

    @Test func `the whole of A5 in its chrome is the content's 301 pt and the rim`() {
        let rects = Self.rects(of: GlancePreviewContent.firstRunInChrome(), scheme: .dark)
        expectRect(rects, "chrome.content", left: 6, top: 6, width: 348, height: 301)
        expectRect(rects, "footer.openApp", top: 6 + 265, height: 28, right: 6 + 340, tolerance: 1)
        #expect(Self.size(of: GlancePreviewContent.firstRunInChrome(), scheme: .dark) == CGSize(
            width: 360,
            height: 313
        ))
    }

    // MARK: Fills

    @Test(arguments: [ColorScheme.light, .dark])
    func `the content has 10 pt corners and a 1 pt line around it`(scheme: ColorScheme) throws {
        let pixels = try Self.render(Self.inApp(), scheme: scheme)
        // Down the left side, through the strip: rim, then the line from 5 to 6 pt, then the strip's surface.
        expectPixel(pixels, column: 10, row: Self.stripRow, rgba(.line, scheme), "the line's outer pixel")
        expectPixel(pixels, column: 11, row: Self.stripRow, rgba(.line, scheme), "the line's inner pixel")
        expectPixel(pixels, column: 12, row: Self.stripRow, rgba(.surface1, scheme), "the strip's first pixel")
        // Across the top, through the header.
        expectPixel(pixels, column: 360, row: 10, rgba(.line, scheme), "the line above the header")
        expectPixel(pixels, column: 360, row: 12, rgba(.surface0, scheme), "the header's first pixel")
        // The top left corner of the content, along the diagonal: the content where its 10 pt corner covers a pixel,
        // and neither the content nor its line where the line's 11 pt corner misses one.
        let content = CGRect(x: 6, y: 6, width: 348, height: Self.inAppHeight - 12)
        var inside = 0
        var outside = 0
        for step in 0 ..< 24 {
            let (column, row) = (12 + step, 12 + step)
            let center = CGPoint(x: (Double(column) + 0.5) / 2, y: (Double(row) + 0.5) / 2)
            if Self.covers(Self.contentShape, in: content, pixel: center) {
                expectPixel(pixels, column: column, row: row, rgba(.surface0, scheme), "the content")
                inside += 1
            } else if Self.misses(Self.lineShape, in: content.insetBy(dx: -1, dy: -1), pixel: center) {
                let pixel = pixels[column, row] ?? []
                let drawn = [rgba(.surface0, scheme), rgba(.line, scheme)].contains { Self.isClose(pixel, $0) }
                #expect(!drawn, "the content or its line reaches past its corner at pixel (\(column), \(row))")
                outside += 1
            }
        }
        #expect(inside >= 10 && outside >= 4, "the diagonal checked \(inside) pixels inside, \(outside) outside")
    }

    /// Whether a macOS release draws glass into an image is not Glance's to answer (views.md §5.1). Where it leaves out
    /// a piece of glass on its own as well, the test stops and says that it cannot tell.
    @Test(arguments: [ColorScheme.light, .dark])
    func `without Increase Contrast the rim is glass and has no outline`(scheme: ColorScheme) throws {
        let alone = try Self.glassImages(scheme: scheme, at: [(360, 40)]) { Self.glass(isDrawn: true) }
        try #require(
            alone.contains { Self.isCovered($0, at: [(360, 40)]) },
            "cannot tell: macOS \(ReferenceImages.release) drew no glass into any of \(Self.glassTries) images"
        )
        // At the side and at the top: the glass covers what is behind it, and where there is none nothing is drawn.
        let rims = [(6, Self.stripRow), (360, 6)]
        let images = try Self.glassImages(scheme: scheme, at: rims) { Self.inApp() }
        for pixels in images.suffix(Self.glassImagesInARow) {
            for (column, row) in rims {
                let rim = try #require(pixels[column, row])
                #expect(rim[3] == 255, "no glass at (\(column), \(row)): \(rim)")
                #expect(rim != rgba(.surface0, scheme), "the rim is drawn as opaque surface-0")
            }
        }
        // Metal has no part in these, so they hold in every image, be the glass in it or not.
        for pixels in images {
            let edge = try #require(pixels[0, Self.stripRow])
            #expect(edge != rgba(.lineStrong, scheme), "the rim has Increase Contrast's outline")
            // Outside the corner there is the glass's own faint shade, 7 of 255 in light and 11 in dark, and no more.
            #expect(try #require(pixels[0, 0])[3] <= 20, "the window shows outside its corner")
        }
    }

    /// Drawing again until the glass is there must not let a rim pass that is glass in some of its images alone.
    @Test(arguments: [2, 3, 9])
    func `glass that is in one image of several is not taken for glass`(several: Int) throws {
        var drawn = 0
        let images = try Self.glassImages(scheme: .dark, at: [(360, 40)]) {
            drawn += 1
            return Self.glass(isDrawn: drawn.isMultiple(of: several))
        }
        let isGlass = images.suffix(Self.glassImagesInARow).map { Self.isCovered($0, at: [(360, 40)]) }
        #expect(isGlass.contains(false), "\(drawn) images drawn")
    }

    /// Increase Contrast and Reduce Transparency each make the rim opaque `surface-0` with a 1 pt `line-strong`
    /// outline; the outer corners are 16 pt and outside them nothing is drawn.
    @Test(arguments: [ColorScheme.light, .dark], [(true, false), (false, true), (true, true)])
    func `with Increase Contrast or Reduce Transparency the rim is opaque and outlined`(
        scheme: ColorScheme,
        settings: (increasedContrast: Bool, reducedTransparency: Bool)
    ) throws {
        let pixels = try Self.render(
            Self.inApp(),
            scheme: scheme,
            increasedContrast: settings.increasedContrast,
            reducedTransparency: settings.reducedTransparency
        )
        let outline = rgba(.lineStrong, scheme)
        let surface = rgba(.surface0, scheme)
        expectPixel(pixels, column: 0, row: Self.stripRow, outline, "the outline's outer pixel")
        expectPixel(pixels, column: 1, row: Self.stripRow, outline, "the outline's inner pixel")
        expectPixel(pixels, column: 2, row: Self.stripRow, surface, "the rim past the outline")
        expectPixel(pixels, column: 9, row: Self.stripRow, surface, "the rim beside the line")
        expectPixel(pixels, column: 10, row: Self.stripRow, rgba(.line, scheme), "the line around the content")
        expectPixel(pixels, column: 719, row: Self.stripRow, outline, "the outline on the right")
        expectPixel(pixels, column: 360, row: 0, outline, "the outline at the top")
        expectPixel(pixels, column: 360, row: Int(Self.inAppHeight) * 2 - 1, outline, "the outline at the bottom")
        // The top left corner of the window, along the diagonal: nothing outside the 16 pt corner, the outline on
        // it, the rim inside.
        let window = CGRect(x: 0, y: 0, width: 360, height: Self.inAppHeight)
        let checked = Self.diagonal(pixels, from: .zero, pixels: 12) { center in
            if Self.misses(Self.outerShape, in: window, pixel: center) {
                return ([0, 0, 0, 0], "outside the corner")
            }
            // Inside the outline: the window's shape one hairline in, its corner one point tighter.
            if Self.covers(Self.outerShape - 1, in: window.insetBy(dx: 1, dy: 1), pixel: center),
               Self.misses(
                   Self.lineShape,
                   in: CGRect(x: 5, y: 5, width: 350, height: Self.inAppHeight - 10),
                   pixel: center
               )
            {
                return (surface, "the rim")
            }
            return nil
        }
        let outside = checked["outside the corner", default: 0]
        let rim = checked["the rim", default: 0]
        #expect(outside >= 3 && rim >= 1, "the diagonal checked \(checked)")
    }

    // MARK: Shapes and pixels

    static let contentShape = GlanceLayout.contentRadius
    static let lineShape = GlanceLayout.contentRadius + 1
    static let outerShape = GlanceWindow.cornerRadius

    /// Whether a continuous rounded rectangle of a radius covers the whole of the pixel around a center, at 2×.
    static func covers(_ radius: CGFloat, in rect: CGRect, pixel center: CGPoint) -> Bool {
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        return corners(of: center).allSatisfy { path.contains($0) }
    }

    /// Whether it covers none of the pixel.
    static func misses(_ radius: CGFloat, in rect: CGRect, pixel center: CGPoint) -> Bool {
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        return !corners(of: center).contains { path.contains($0) }
    }

    /// Whether a pixel is a color within 2 of 255 on every channel.
    static func isClose(_ pixel: [Int], _ color: [Int]) -> Bool {
        pixel.count == 4 && zip(pixel, color).allSatisfy { abs($0 - $1) <= 2 }
    }

    /// The corners of a pixel at 2× around its center, a hair inside it.
    static func corners(of center: CGPoint) -> [CGPoint] {
        let half = 0.24
        return [
            CGPoint(x: center.x - half, y: center.y - half), CGPoint(x: center.x + half, y: center.y - half),
            CGPoint(x: center.x - half, y: center.y + half), CGPoint(x: center.x + half, y: center.y + half),
        ]
    }

    /// Checks pixels along the diagonal from a point, at 2×, against what `expected` says each should be, and counts
    /// how many of each kind were checked.
    static func diagonal(
        _ pixels: Pixels,
        from origin: CGPoint,
        pixels count: Int,
        expected: (CGPoint) -> ([Int], String)?,
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> [String: Int] {
        var checked: [String: Int] = [:]
        let first = (Int(origin.x * 2), Int(origin.y * 2))
        for step in 0 ..< count {
            let column = first.0 + step
            let row = first.1 + step
            let center = CGPoint(x: (Double(column) + 0.5) / 2, y: (Double(row) + 0.5) / 2)
            guard let (color, what) = expected(center) else { continue }
            expectPixel(pixels, column: column, row: row, color, what, sourceLocation: sourceLocation)
            checked[what, default: 0] += 1
        }
        return checked
    }

    // MARK: Rendering

    /// A view in Glance's whole width, at 2×, with Sight's own Increase Contrast and Reduce Transparency switches.
    static func render(
        _ view: some View,
        scheme: ColorScheme,
        increasedContrast: Bool = false,
        reducedTransparency: Bool = false
    ) throws -> Pixels {
        // Set inside the preview frame, which fixes both to off for every other render.
        let framed = GlancePreviewFrame(scheme: scheme, width: GlanceWindow.width) {
            view
                .environment(\.sightIncreasedContrast, increasedContrast)
                .environment(\.sightReducedTransparency, reducedTransparency)
        }
        let renderer = HostedProcess.renderer(of: framed)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return try #require(Pixels(image))
    }

    /// A piece of glass on its own, or the room it would take.
    static func glass(isDrawn: Bool) -> some View {
        Color.clear.glassEffect(isDrawn ? .regular : .identity, in: Rectangle()).frame(height: 40)
    }

    /// How many images are drawn at most before one without its glass counts as having none.
    static let glassTries = 10

    /// How many images one after the other have to have the glass.
    static let glassImagesInARow = 3

    /// Whether every one of some pixels is covered, as by glass.
    static func isCovered(_ pixels: Pixels, at places: [(Int, Int)]) -> Bool {
        places.allSatisfy { pixels[$0, $1]?[3] == 255 }
    }

    /// The images of a view with glass at some pixels: drawn again until every one of them is covered, and then twice
    /// more, so that a view passes only if its glass stays.
    ///
    /// The graphics processor draws the glass. When Metal can't make what it needs for that, SwiftUI leaves the glass
    /// out of that image, says nothing, and tries again at the next (views.md §5.1). What Metal has made is kept, so
    /// the images after one with its glass have theirs.
    static func glassImages(
        scheme: ColorScheme, at places: [(Int, Int)], of view: () -> some View
    ) throws -> [Pixels] {
        var images = try [render(view(), scheme: scheme)]
        while !isCovered(images[images.count - 1], at: places), images.count < glassTries, SpareTime.wait() {
            try images.append(render(view(), scheme: scheme))
        }
        for _ in 1 ..< glassImagesInARow {
            try images.append(render(view(), scheme: scheme))
        }
        return images
    }

    /// The rectangles of the probed parts, in Glance's coordinates.
    static func rects(of view: some View, scheme: ColorScheme) -> [String: CGRect] {
        FrameCheck.rects(of: view, scheme: scheme, width: GlanceWindow.width)
    }

    /// The rendered size in points.
    static func size(of view: some View, scheme: ColorScheme) -> CGSize {
        FrameCheck.size(of: view, scheme: scheme, width: GlanceWindow.width)
    }
}
