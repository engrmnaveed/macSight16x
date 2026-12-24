// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The ledger's columns in B9's places (`.nr`): each subview in its column, at the column's width
/// (`NetworkLayout.columns`), `space-3` apart, with the row's own padding at each side (16 before, 8 after), centred in
/// a row at least `minHeight` high; a row whose cells need more keeps `NetworkLayout.rowPadding` above and below them.
/// The header and every row lay out with it, so the columns line up. There may be fewer subviews than columns: the
/// chevron's column, which 1× leaves empty, has none.
struct NetworkColumns: Layout {
    let minHeight: CGFloat
    let showsFirstSeen: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? WindowLayout.detailSize(window: WindowLayout.firstSize).width
        let columns = NetworkLayout.columns(width: width, showsFirstSeen: showsFirstSeen)
        let height = zip(subviews, columns).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: max(minHeight, height + 2 * NetworkLayout.rowPadding))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let columns = NetworkLayout.columns(width: bounds.width, showsFirstSeen: showsFirstSeen)
        var leading = bounds.minX + NetworkLayout.rowLeading
        for (subview, column) in zip(subviews, columns) {
            subview.place(
                at: CGPoint(x: leading, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: column, height: nil)
            )
            leading += column + NetworkLayout.columnGap
        }
    }
}

/// The three columns of the list by program (`NetworkLayout.programColumns`), each subview in its column from the top,
/// with the row's padding around them. The header, every row and what an open row adds lay out with it, so the columns
/// line up. There may be fewer subviews than columns.
struct NetworkProgramColumns: Layout {
    var paddingAbove: CGFloat = 0
    var paddingBelow: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? WindowLayout.detailSize(window: WindowLayout.firstSize).width
        let height = zip(subviews, NetworkLayout.programColumns(width: width)).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: paddingAbove + height + paddingBelow)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var leading = bounds.minX + NetworkLayout.rowLeading
        for (subview, column) in zip(subviews, NetworkLayout.programColumns(width: bounds.width)) {
            subview.place(
                at: CGPoint(x: leading, y: bounds.minY + paddingAbove),
                proposal: ProposedViewSize(width: column, height: nil)
            )
            leading += column + NetworkLayout.columnGap
        }
    }
}
