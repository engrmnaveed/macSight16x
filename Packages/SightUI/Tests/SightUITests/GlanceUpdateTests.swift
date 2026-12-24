// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Glance's line for a newer version of Sight (docs/engineering/views.md §19.6): where it stands, when it is not there,
/// what it says and what it does.
@MainActor
struct GlanceUpdateTests {
    private static let line = UpdateSamples.glance

    @MainActor
    private final class Pressed {
        var times = 0
    }

    private static func glance(
        _ update: GlanceUpdate?,
        content: GlanceContent = .strip(GlanceSamples.calm),
        actors: GlanceActors? = nil,
        limit: CGFloat = .infinity,
        open: (@MainActor () -> Void)? = {}
    ) -> GlanceView<EmptyView> {
        GlanceView(content, actors: actors, update: update, heightLimit: limit, actions: GlanceActions(
            tiles: [], onSelectTile: { _ in }, onBack: {}, onOpenWindow: { _ in }, onOpenUpdate: open
        ))
    }

    private static func rects(_ glance: GlanceView<EmptyView>, scheme: ColorScheme = .light) -> [String: CGRect] {
        GlanceChromeTests.rects(of: glance, scheme: scheme)
    }

    // MARK: Where it stands

    /// The strip ends at 139, rim included. A line, the row's 36, a line, and the footer.
    @Test(arguments: [ColorScheme.light, .dark])
    func `it stands on the footer and makes Glance as much taller`(scheme: ColorScheme) {
        let glance = Self.glance(Self.line)
        let rects = Self.rects(glance, scheme: scheme)
        expectRect(rects, "update", left: 6, top: 140, width: 348, height: 36)
        expectRect(rects, "update.text", left: 18, height: 14, tolerance: 1)
        expectRect(rects, "update.button", top: 144, height: 28, right: 346)
        expectRect(rects, "footer", left: 6, top: 177, width: 348, height: 44)
        #expect(GlanceChromeTests.size(of: glance, scheme: scheme).height == GlanceChromeTests.inAppHeight + 37)
    }

    @Test func `it stands under the agents`() throws {
        let rects = Self.rects(Self.glance(Self.line, actors: GlanceActorsSamples.withApps))
        let middle = try #require(rects["middle"])
        expectRect(rects, "update", top: middle.maxY + 1, height: 36)
    }

    /// The line never scrolls away, and Glance grows no taller for it than it may.
    @Test(arguments: [640, 400] as [CGFloat])
    func `past the limit the line stays with the footer`(limit: CGFloat) {
        let actors = GlanceActors.listed(GlanceActorList(
            rows: GlanceActorsSamples.rows,
            online: GlanceOnline(
                line: "38 apps and macOS are also online.",
                programs: (1 ... 40).map { GlanceOnline.Program(name: AgentWords(name: "App \($0)")) },
                more: "12 more."
            ),
            open: .online
        ))
        let glance = Self.glance(Self.line, actors: actors, limit: limit)
        #expect(GlanceChromeTests.size(of: glance, scheme: .dark) == CGSize(width: 360, height: limit))
        let rects = Self.rects(glance)
        expectRect(rects, "footer", top: limit - 6 - 44, height: 44)
        expectRect(rects, "update", top: limit - 6 - 44 - 37, height: 36)
    }

    /// The longest pair of versions the words can have still leaves the button whole.
    @Test func `a long line gives way to its button`() throws {
        let long = GlanceUpdate(
            text: "Version 1000.1000.1000 (100000000) is available, and more words than there is room for.",
            button: "Update…"
        )
        let (rects, short) = (Self.rects(Self.glance(long)), Self.rects(Self.glance(Self.line)))
        #expect(rects["update.button"] == short["update.button"])
        #expect(try #require(rects["update.text"]).maxX <= #require(rects["update.button"]).minX)
    }

    // MARK: When it is not there

    @Test func `without a newer version it leaves no trace`() {
        for glance in [Self.glance(nil), Self.glance(Self.line, open: nil)] {
            #expect(Self.rects(glance)["update"] == nil)
            #expect(GlanceChromeTests.size(of: glance, scheme: .light).height == GlanceChromeTests.inAppHeight)
        }
    }

    @Test func `a dropdown has none`() {
        let glance = Self.glance(Self.line, content: GlanceViewTests.cpu)
        let without = Self.glance(nil, content: GlanceViewTests.cpu)
        #expect(Self.rects(glance)["update"] == nil)
        #expect(GlanceChromeTests.size(of: glance, scheme: .light) == GlanceChromeTests.size(
            of: without,
            scheme: .light
        ))
    }

    // MARK: Its inks

    /// An update is nothing that needs the person: no color of a status, and no accent.
    @Test(arguments: [ColorScheme.light, .dark])
    func `it is drawn in ink on the footer's surface`(scheme: ColorScheme) throws {
        let view = GlanceUpdateRow(update: Self.line, open: {}).frame(width: 348)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        expectFill(pixels, at: CGPoint(x: 4, y: 18), rgba(.surface0, scheme), "the row")
        for (name, ink) in [("update.text", ColorToken.ink2), ("update.button", .ink)] {
            let inked = try mostInked(pixels, in: #require(rects[name]), background: rgba(.surface0, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
    }

    // MARK: What it says and does

    /// The Tab key leads to the button alone, and "Update…" says nothing of what.
    @Test(.readsAccessibilityTree) func `the button says its line too, and opens the window`() throws {
        let pressed = Pressed()
        let tree = AccessibilityTree(GlanceUpdateRow(update: Self.line) { pressed.times += 1 })
        #expect(tree.elements.map(\.words) == ["AXStaticText | Version 1.0.1 is available.", "AXButton | Update…"])
        let button = try #require(tree.button("Update…"))
        #expect(button.help == "Version 1.0.1 is available.")
        #expect(button.press() && pressed.times == 1)
    }

    /// Demo mode shows the line, and nothing about updates can be pressed there.
    @Test(.readsAccessibilityTree) func `a line with nothing to press is its words, in the same place`() {
        let words = GlanceUpdate(text: "Version 1.0.1 is available.", button: nil)
        #expect(AccessibilityTree(GlanceUpdateRow(update: words, open: {})).elements.map(\.words)
            == ["AXStaticText | Version 1.0.1 is available."])
        let (alone, beside) = (Self.rects(Self.glance(words)), Self.rects(Self.glance(Self.line)))
        #expect(alone["update.text"] == beside["update.text"] && alone["update"] == beside["update"])
    }
}
