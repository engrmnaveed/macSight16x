// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
@testable import SightUI
import Testing

/// That nothing of a page is seen under the window's title and toolbar (docs/engineering/views.md §7.1): what a page
/// scrolls past its top ends at the hairline, as the frames draw it.
///
/// The window is the app's own, over the sample day, at its least size. It is never shown, but it draws what stands
/// under its title when it is asked to. What a person sees there on a screen is theirs to look at (views.md §7.8).
@Suite(.timeLimit(.minutes(30)))
@MainActor
struct MainWindowStripTests {
    /// Light and dark, each without Increase Contrast and with it.
    private nonisolated static let looks: [NSAppearance.Name] = [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
    ]

    @Test(arguments: looks)
    func `a page scrolled to its end leaves the strip over it as it was`(look: NSAppearance.Name) async throws {
        let shown = WindowOnTheSampleDay(size: WindowLayout.minimumSize)
        defer { shown.close() }
        shown.window.appearance = NSAppearance(named: look)
        var tooShort: [MainSection] = []
        for section in shown.state.sections {
            await shown.show(section)
            if try shown.pageIsLongerThanItsRoom {
                try Self.expectAStillStrip(over: shown, "\(section)")
            } else {
                tooShort.append(section)
            }
        }
        // Its few rows have the room they need, so there is nothing to try.
        #expect(tooShort == [.agents])
        await shown.show(.system, at: .detail)
        try Self.expectAStillStrip(over: shown, "System at 4×")
        await shown.showCPUDetail()
        try Self.expectAStillStrip(over: shown, "the CPU detail")
    }

    /// Draws the window with the page at its top and at its end. The strip is the same both times, to the pixel, and
    /// the page under it is not, or the drawing would show nothing.
    private static func expectAStillStrip(over shown: WindowOnTheSampleDay, _ page: Comment) throws {
        let top = try shown.drawn()
        try shown.scroll(toEnd: true)
        let end = try shown.drawn()
        #expect(top.page != end.page, "\(page): the page is drawn the same at its end")
        #expect(top.strip == end.strip, "\(page): what is scrolled shows in the strip")
    }
}
