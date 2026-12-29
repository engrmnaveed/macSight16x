// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The main window's sizes (screen-spec B; the frames' `.win`, `.side`, `.tbar` and `.view`), and the content width
/// the System grid's columns are worked out from (pull request D's rule; the numbers it needs are here).
struct WindowLayoutTests {
    /// How wide the sidebar is, is measured in the window: `MainWindowRoomTests`, and `MainWindowTests` in `Tests/App`.
    @Test func `the window's sizes are the spec's and the frames'`() {
        #expect(WindowLayout.firstSize == CGSize(width: 1180, height: 760))
        #expect(WindowLayout.minimumSize == CGSize(width: 960, height: 600))
        #expect(WindowLayout.toolbarHeight == 52)
        #expect(WindowLayout.sidebarRowHeight == 30)
    }

    /// `.view`'s padding: 20 above and below (`space-5`, "window content edge padding"), 24 at the sides
    /// (`space-6`).
    @Test func `the content's insets are the frames' 20 and 24`() {
        let insets = WindowLayout.contentInsets
        #expect(insets == EdgeInsets(top: 20, leading: 24, bottom: 20, trailing: 24))
        #expect(insets.top == SightSpacing.space5 && insets.leading == SightSpacing.space6)
    }

    /// `.tbar`'s padding: 20 before the first item, 16 after the last (`space-5`, `space-4`).
    @Test func `the toolbar's insets are the frames' 20 and 16`() {
        #expect(WindowLayout.toolbarLeading == 20)
        #expect(WindowLayout.toolbarTrailing == 16)
        #expect(WindowLayout.toolbarSpacing == SightSpacing.space2)
    }

    /// The area right of the sidebar and under the toolbar: 972 × 708 at the first size, 752 × 548 at the minimum
    /// (the plan's numbers for the render checks).
    @Test func `the detail area is the window less the sidebar and the toolbar`() {
        #expect(WindowLayout.detailSize(window: WindowLayout.firstSize) == CGSize(width: 972, height: 708))
        #expect(WindowLayout.detailSize(window: WindowLayout.minimumSize) == CGSize(width: 752, height: 548))
    }

    /// The width inside the content's insets: 924 at 1180 (three columns of 300 with 12 between) and 704 at 960 (two
    /// of 346). The rule that picks the number of columns from it is D's.
    @Test func `the content width is the detail less its insets`() {
        #expect(WindowLayout.contentWidth(window: 1180) == 924)
        #expect(WindowLayout.contentWidth(window: 960) == 704)
        #expect((WindowLayout.contentWidth(window: 1180) - 2 * SightSpacing.space3) / 3 == 300)
        #expect((WindowLayout.contentWidth(window: 960) - SightSpacing.space3) / 2 == 346)
    }

    /// The first open is 1180 × 760 where the screen has room, and the screen's room where it has less, never below
    /// the minimum.
    @Test(arguments: [
        (CGSize(width: 1512, height: 944), CGSize(width: 1180, height: 760)),
        (CGSize(width: 1180, height: 760), CGSize(width: 1180, height: 760)),
        (CGSize(width: 1024, height: 700), CGSize(width: 1024, height: 700)),
        (CGSize(width: 1440, height: 650), CGSize(width: 1180, height: 650)),
        (CGSize(width: 800, height: 500), CGSize(width: 960, height: 600)),
    ])
    func `the first size fits the screen`(visible: CGSize, expected: CGSize) {
        #expect(WindowLayout.firstSize(fitting: visible) == expected)
    }

    @Test func `the minimum is no larger than the first size`() {
        #expect(WindowLayout.minimumSize.width <= WindowLayout.firstSize.width)
        #expect(WindowLayout.minimumSize.height <= WindowLayout.firstSize.height)
    }

    /// The segmented control (`.seg`): 34 tall, 28 tall segments, 2 between and around them, a 1 pt border, and
    /// corners of 8 outside and 6 inside (8 − 2, the concentric rule). Segment padding across is 8, not the CSS's
    /// 10, and the glyph sits 4 from its label, not 6: both off the spacing scale (views.md §7).
    @Test func `the segmented control's sizes`() {
        #expect(WindowLayout.segmentedHeight == 34)
        #expect(WindowLayout.segmentHeight == SightSize.sizeHit)
        #expect(WindowLayout.segmentInset == SightSpacing.space0_5)
        #expect(WindowLayout.segmentPadding == SightSpacing.space2)
        #expect(WindowLayout.segmentGlyphSpacing == SightSpacing.space1)
        #expect(WindowLayout.segmentedRadius == SightRadius.radiusMd)
        #expect(WindowLayout.segmentRadius == SightRadius.radiusMd - SightSpacing.space0_5)
        #expect(WindowLayout.depthGlyphSide == 11)
    }
}
