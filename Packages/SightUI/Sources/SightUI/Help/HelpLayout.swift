// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the help window (docs/engineering/views.md §21.3). No frame draws it, so it takes the main window's
/// sidebar, toolbar and content edges, and the cards of Settings.
public enum HelpLayout {
    /// The size the window opens at.
    public static let firstSize = CGSize(width: 760, height: 560)

    /// The smallest the window can be made, its toolbar in it: a line of the text still has about 45 letters.
    public static let minimumSize = CGSize(width: 600, height: 400)

    // MARK: The list

    /// The width of the list of pages: the main window's sidebar and 32 more, so that no page's title is cut. In a low
    /// window the list scrolls, and where macOS always shows scroll bars, its bar takes 17 of the width.
    static let sidebarWidth = WindowLayout.sidebarWidth + SightSpacing.space8

    /// What macOS leaves free at either side of a row of a list in the sidebar style (seen on macOS 27.2). It is the
    /// system's, and here for the pictures and the tests: a title has the rest.
    static let sidebarEdge = SightSpacing.space4

    /// Around the sentences over the pages and under them. At the sides they stand where a page's title does.
    static let noteInsets = EdgeInsets(
        top: SightSpacing.space1,
        leading: SightSpacing.space2,
        bottom: SightSpacing.space3,
        trailing: SightSpacing.space2
    )

    /// Between two of them.
    static let noteSpacing = SightSpacing.space1

    // MARK: A page

    /// Around a page: the main window's content edges.
    static let contentInsets = WindowLayout.contentInsets

    /// The most a line runs across: what the window has room for as it opens. In a wider one the lines stay as long.
    static let textWidth = firstSize.width - sidebarWidth - contentInsets.leading - contentInsets.trailing

    /// Between the title and the line under it.
    static let titleSpacing = SightSpacing.space1

    /// Between two sections.
    static let sectionSpacing = SightSpacing.space6

    /// Between a heading and what is under it, and between two blocks.
    static let blockSpacing = SightSpacing.space2

    /// Around a row of a table: a row of Settings.
    static let rowInsets = SettingsLayout.rowInsets

    /// The height of a line of the text: how far an arrow key takes the page.
    public static let lineHeight = TypeStyle.body.lineHeight
}
