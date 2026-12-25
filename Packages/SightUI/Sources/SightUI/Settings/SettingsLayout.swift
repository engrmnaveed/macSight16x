// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the Settings window that the frames state, and what follows from them (E1's `.setwin`, `.setbody` and
/// `.setrow`). A size off the spacing scale is snapped to it (docs/engineering/views.md §17.5).
public enum SettingsLayout {
    /// The window's width (`.setwin`: 680 px). Its height is the open tab's own.
    public static let width: CGFloat = 680

    /// The most height a tab takes before it scrolls, the same for every tab (docs/engineering/views.md §17.4). No
    /// frame has a tab this high. It is about what a display of 1440 × 900 leaves under the menu bar and above the
    /// Dock, less the window's title and tabs. A display with less room gives less.
    public static let tallestTab: CGFloat = 700

    /// Around a tab's sections (E1: 16 above, 24 at the sides, 20 below).
    static let contentInsets = EdgeInsets(
        top: SightSpacing.space4,
        leading: SightSpacing.space6,
        bottom: SightSpacing.space5,
        trailing: SightSpacing.space6
    )

    /// Between two sections (E1: 16 px).
    static let sectionSpacing = SightSpacing.space4

    /// Between a section's title and its card (E1: 6 px, off the scale: `space-1`).
    static let titleSpacing = SightSpacing.space1

    /// A section's title stands in from the card's edge (E1: 4 px).
    static let titleInset = SightSpacing.space1

    /// The least height of a row (`.setrow`: 44 px, `size-row-2`).
    static let rowHeight = SightSize.sizeRow2

    /// Around a row's parts (`.setrow`: 8 and 16 px).
    static let rowInsets = EdgeInsets(
        top: SightSpacing.space2,
        leading: SightSpacing.space4,
        bottom: SightSpacing.space2,
        trailing: SightSpacing.space4
    )

    /// Between a row's words and its controls (`.setrow`: 12 px).
    static let rowSpacing = SightSpacing.space3

    /// The mark in the About row, as a multiple of the menu bar glyph (`.s32`).
    static let markMultiple: CGFloat = 2

    // MARK: The meter's rows (E2)

    /// A row of the list of the meter's rows (E2: 36 px, 4 above and below, 12 at the sides).
    static let meterRowHeight = SightSize.sizeRow

    /// Around a row's parts.
    static let meterRowInsets = EdgeInsets(
        top: SightSpacing.space1,
        leading: SightSpacing.space3,
        bottom: SightSpacing.space1,
        trailing: SightSpacing.space3
    )

    /// Between a row that is dragged and the list's edges, so the row's own shape shows. No frame draws a drag.
    static let meterRowEdge = SightSpacing.space0_5

    /// A line of the grip (`.grip`: 12 × 1.5 px), and what is between its two (3 px).
    static let gripSize = CGSize(width: 12, height: 1.5)
    static let gripGap: CGFloat = 3

    // MARK: The meter's preview (E2)

    /// The preview's height (E2: 36 px, a row's).
    static let previewHeight = SightSize.sizeRow

    /// Between its items, and at its ends (E2: 12 px).
    static let previewSpacing = SightSpacing.space3

    /// The stand-in for another app's item (E2's `.ph`: 14 × 9 px).
    static let previewItem = CGSize(width: 14, height: 9)

    // MARK: The notices

    /// The sheet that shows the notices: wide enough for the license's 80 columns, and lower than the window it
    /// comes out of can be on a small display. No frame draws it.
    static let noticesSize = CGSize(width: 620, height: 480)

    /// Around the parts of a sheet.
    static let sheetInset = SightSpacing.space5

    // MARK: A question

    /// The width of a sheet that only asks, which is as high as its words: the update window's. No frame draws one.
    static let questionWidth = UpdateLayout.width

    /// Between the question and what follows from it, and between two of those lines.
    static let questionSpacing = SightSpacing.space2
}
