// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the update window (docs/engineering/views.md §19.5). No frame draws it, so it takes the distances of the
/// frames it is nearest to: the hold prompt's footer and Settings' cards.
enum UpdateLayout {
    /// The window's width. Its height is its content's.
    static let width: CGFloat = 440

    /// At the window's sides, and above and under the words.
    static let side = SightSpacing.space5

    /// How wide the words, the notes and the bar are.
    static let contentWidth = width - 2 * side

    /// The least height of the words: a headline of two lines and a line under it, which is also enough for a headline
    /// of one line, the line under it and a bar. So the window keeps its height from a check to its answer and through
    /// an update, and only an offer is taller.
    static let leastWords = 2 * TypeStyle.heading.lineHeight + lineSpacing + TypeStyle.body.lineHeight

    /// Between the headline and the line under it.
    static let lineSpacing = SightSpacing.space1

    /// Between the words and what stands under them: the notes, and what the button does.
    static let partSpacing = SightSpacing.space4

    /// Above the footer's buttons and under them.
    static let footerPadding = SightSpacing.space3

    /// The footer, its line included, also while it has no button.
    static let footerHeight = SightSize.sizeHit + 2 * footerPadding

    // MARK: The bar

    /// The bar of a download, and the space above it.
    static let bar = SightSpacing.space1
    static let barSpacing = SightSpacing.space3

    // MARK: The notes

    /// Between the notes' heading and their card, and where the heading starts (E1's `.lbl`).
    static let notesTitleSpacing = SightSpacing.space1

    /// Around the notes in their card, and between two of them.
    static let notesInset = SightSpacing.space3
    static let noteSpacing = SightSpacing.space1

    /// The most the notes take before they scroll: nine lines, and half of the next, which shows that there is more.
    static let notesMaximum = notesInset + 9.5 * TypeStyle.body.lineHeight + 9 * noteSpacing
}
