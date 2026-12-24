// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the Settings window that the frames state, and what follows from them (E1's `.setwin`, `.setbody` and
/// `.setrow`). A size off the spacing scale is snapped to it (docs/engineering/views.md §17.5).
public enum SettingsLayout {
    /// The window's width (`.setwin`: 680 px). Its height is the open tab's own.
    public static let width: CGFloat = 680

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

    // MARK: The notices

    /// The sheet that shows the notices: wide enough for the license's 80 columns, and lower than the window it
    /// comes out of can be on a small display. No frame draws it.
    static let noticesSize = CGSize(width: 620, height: 480)

    /// Around the sheet's parts.
    static let noticesInset = SightSpacing.space5
}
