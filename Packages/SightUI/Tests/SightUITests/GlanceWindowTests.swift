// SPDX-License-Identifier: Apache-2.0

import AppKit
@testable import SightUI
import SwiftUI
import Testing

/// That a window draws what stands under VoiceOver's focus in Glance: the strip's tiles and an open dropdown's header
/// (docs/engineering/views.md §5.1).
///
/// On macOS 27.0 an image leaves out everything under SwiftUI's `accessibilityFocused`, so images are drawn without it
/// (`ReadingFocusTests`), and no image can say what a window does. This test asks a window: Glance hosted as the app
/// hosts it, in a borderless panel that is never shown, with the modifier in place. It answers for the macOS release it
/// runs on, and for no other.
///
/// Each window is made in a process of its own (an exit test), so that a window that hangs ends only that process.
///
/// One of the two files of this package that may import AppKit (architecture.md §3): only AppKit makes the window.
@MainActor
struct GlanceWindowTests {
    /// What Glance shows, by the parts that stand under the focus.
    enum Shown: String, CaseIterable, Codable {
        case strip
        case cpuHeader
        case networkHeader

        @MainActor
        var content: GlanceContent {
            switch self {
            case .strip: GlanceViewTests.strip
            case .cpuHeader: GlanceViewTests.cpu
            case .networkHeader: GlanceViewTests.network
            }
        }

        /// The parts that must be laid out.
        var parts: [String] {
            switch self {
            case .strip:
                (0 ..< 4).flatMap { ["tile.\($0).label", "tile.\($0).sparkline"] }
                    + ["tile.0.value", "tile.1.value", "tile.2.received", "tile.2.sent", "tile.3.value"]
            case .cpuHeader: ["header.title", "header.detail", "header.value"]
            case .networkHeader: ["header.title", "header.received", "header.sent"]
            }
        }

        /// The regions that must be drawn in, probed outside the focus.
        var regions: [String] {
            switch self {
            case .strip: (0 ..< 4).map { "tile.\($0)" }
            case .cpuHeader, .networkHeader: ["header"]
            }
        }
    }

    /// A window that hangs ends its process after ten minutes, and that fails the test. A time limit on the test would
    /// say so, and go on waiting for the process.
    @Test(arguments: Shown.allCases)
    func `a window lays out and draws what stands under VoiceOver's focus`(shown: Shown) async {
        await #expect(processExitsWith: .success) { [shown] in
            alarm(600)
            try await Self.check(shown)
        }
    }

    /// Hosts what Glance shows in a window and checks each part and region of it.
    ///
    /// The footer stands outside the focus, so a window that works draws it on every release. Without it, or without
    /// the modifier, the test stops and says that it cannot tell; only past that is a missing part a fault of the
    /// product.
    static func check(_ shown: Shown) throws {
        let hosted = HostedGlance(GlanceViewTests.glance(shown.content))
        #expect(!hosted.panel.isVisible)
        try #require(hosted.rects["readingFocus"] != nil, "cannot tell: the modifier is not in the window")
        let footer = try #require(hosted.rects["footer"], "cannot tell: the window did not lay out its footer")
        let pixels = try #require(hosted.pixels(), "cannot tell: the window gave no drawing")
        try #require(Self.drawn(pixels, in: footer) > 100, "cannot tell: the window did not draw its footer")
        for part in shown.parts {
            #expect(hosted.rects[part] != nil, "\(part) was not laid out")
        }
        for name in shown.regions {
            let region = try #require(hosted.rects[name], "\(name) was not laid out")
            // The back button stands in the header's region and not under the focus.
            let left = max(region.minX, hosted.rects["header.back"]?.maxX ?? 0) + 2
            let inside = CGRect(x: left, y: region.minY + 2, width: region.maxX - 2 - left, height: region.height - 4)
            let drawn = Self.drawn(pixels, in: inside)
            #expect(drawn > 100, "\(name) is empty: \(drawn) pixels differ from its background")
        }
    }

    // MARK: Scroll bars that always show

    /// macOS shows scroll bars always while a mouse is connected, or where the person asks for it. The bar then takes
    /// its width from what scrolls, which a tile does not have: "↓ 999 MB/s" would be cut (`TileFitTests`). So the
    /// tiles stand outside what scrolls. No image shows a bar, so this asks a window, with the setting made for its
    /// process alone.
    @Test func `with scroll bars always shown no tile is narrower, and the rows have their form`() async {
        await #expect(processExitsWith: .success) {
            alarm(600)
            ScrollBars.always.set()
            try await Self.checkBesideABar()
        }
    }

    /// Hosts Glance at 10:02 with a row and the line for the apps both there, which is more than its 640 pt.
    static func checkBesideABar() throws {
        let actors = GlanceActorsSamples.openClawOpen
        let drawn = { (limit: CGFloat) in
            HostedGlance(GlanceView(
                GlanceViewTests.strip, actors: actors, heightLimit: limit, actions: GlanceViewTests.actions
            )).rects
        }
        let whole = drawn(.infinity)
        let rects = drawn(GlanceWindow.maximumHeight)
        let content = GlanceLayout.contentWidth
        let middle = try #require(rects["middle"], "cannot tell: the window did not lay out what scrolls")
        try #require(middle.width < content - 10, "cannot tell: no scroll bar took any width")
        #expect(rects["strip"]?.width == content)
        for tile in 0 ..< 4 {
            let name = "tile.\(tile)"
            #expect(rects[name] != nil && rects[name] == whole[name], "\(name) moved")
        }
        // The same parts, the form of an open row's places among them, and none under the bar.
        #expect(Set(rects.keys) == Set(whole.keys))
        for (name, rect) in rects where name.hasPrefix("row.") || name.hasPrefix("place") || name.hasPrefix("online") {
            #expect(rect.maxX <= middle.maxX + 0.5, "\(name) is under the scroll bar")
        }
    }

    /// How many pixels of a region stand out from its background, the color most of its pixels have.
    static func drawn(_ pixels: Pixels, in region: CGRect) -> Int {
        let rows = Int(region.minY * HostedGlance.scale) ..< Int(region.maxY * HostedGlance.scale)
        let columns = Int(region.minX * HostedGlance.scale) ..< Int(region.maxX * HostedGlance.scale)
        let colors = rows.flatMap { row in columns.compactMap { pixels[$0, row] } }
        let counts = Dictionary(grouping: colors) { $0 }.mapValues(\.count)
        guard let background = counts.max(by: { $0.value < $1.value })?.key else { return 0 }
        return colors.count { color in zip(color, background).contains { abs($0 - $1) > 40 } }
    }
}

/// When macOS shows scroll bars, set for the process of an exit test, so that no machine's own setting decides a test.
enum ScrollBars: String, CaseIterable, Codable {
    case whenScrolling = "WhenScrolling"
    /// As with a mouse connected: the bar takes its width from what scrolls.
    case always = "Always"

    /// Makes the setting for this process alone. Nothing is written.
    func set() {
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleShowScrollBars"] = rawValue
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}

/// Glance in a panel made as the app's is (`GlancePanel`), laid out and never shown.
@MainActor
private struct HostedGlance {
    /// Pixels to a point, whatever the display.
    static let scale: CGFloat = 2

    let panel: NSPanel
    let rects: [String: CGRect]
    private let hosting: NSViewController

    init(_ glance: GlanceView<EmptyView>) {
        let box = RectBox()
        let hosting = NSHostingController(rootView: GlanceHanger(onHeightChange: { _ in }, content: { glance })
            .environment(\.frameProbesEnabled, true)
            .coordinateSpace(.named(FrameProbe.space))
            .onPreferenceChange(FrameProbe.Key.self) { box.set($0) })
        hosting.sizingOptions = []
        let size = hosting.sizeThatFits(in: CGSize(width: GlanceWindow.width, height: GlanceWindow.maximumHeight))
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = hosting.view
        hosting.view.frame = CGRect(origin: .zero, size: size)
        hosting.view.layoutSubtreeIfNeeded()
        self.hosting = hosting
        rects = box.rects
    }

    /// What the panel's content draws, through AppKit.
    func pixels() -> Pixels? {
        let bounds = hosting.view.bounds
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bounds.width * Self.scale),
            pixelsHigh: Int(bounds.height * Self.scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = bounds.size
        hosting.view.cacheDisplay(in: bounds, to: bitmap)
        return bitmap.cgImage.flatMap(Pixels.init)
    }
}
