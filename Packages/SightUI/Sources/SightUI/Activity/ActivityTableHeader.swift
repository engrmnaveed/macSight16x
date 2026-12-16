// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The table's columns in B4's places (`.r4`): each subview in its column, at the column's width
/// (`ActivityLayout.tableColumns`), `space-3` apart and `space-3` in from each side, centred in a row at least
/// `minHeight` high. The header and every row lay out with it, with the amounts or without them, so the columns line
/// up.
struct ActivityTableColumns: Layout {
    let minHeight: CGFloat
    let showsAmounts: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? WindowLayout.detailSize(window: WindowLayout.firstSize).width
        let columns = ActivityLayout.tableColumns(width: width, showsAmounts: showsAmounts)
        let height = zip(subviews, columns).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: max(minHeight, height))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let columns = ActivityLayout.tableColumns(width: bounds.width, showsAmounts: showsAmounts)
        var leading = bounds.minX + SightSpacing.space3
        for (subview, column) in zip(subviews, columns) {
            subview.place(
                at: CGPoint(x: leading, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: column, height: nil)
            )
            leading += column + SightSpacing.space3
        }
    }
}

/// The table's header (B4: `.tr.th`): `size-row-compact` high on `surface-2`, the titles in `caption` and `ink-3`, Sent
/// and Received at the trailing edge of their columns. Every title but What happened is a button that sorts by its
/// column, the column sorted by showing a chevron for its way (`.g.chev`), down for the newest, largest, strictest or
/// last first. Every title is a header for VoiceOver. While Sent and Received are not shown, their titles are not
/// either, and the order drawn is the one in force (`ActivitySort.inForce`). It is opaque, so rows scroll under it
/// where it sticks.
struct ActivityTableHeader: View {
    @Binding var sort: ActivitySort
    let showsAmounts: Bool

    var body: some View {
        ActivityTableColumns(minHeight: SightSize.sizeRowCompact, showsAmounts: showsAmounts) {
            title(ActivityText.columnTime, .time)
            title(ActivityText.columnActor, .actor)
            Text(verbatim: ActivityText.columnWhat)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("header.what")
            title(ActivityText.columnDestination, .destination)
            if showsAmounts {
                title(ActivityText.columnSent, .sent, alignment: .trailing)
                title(ActivityText.columnReceived, .received, alignment: .trailing)
            }
            title(ActivityText.columnVerdict, .verdict)
        }
        .background(SightColor.surface2)
        .frameProbe("header")
    }

    private func title(_ title: String, _ column: ActivitySort.Column, alignment: Alignment = .leading) -> some View {
        let shown = sort.inForce(showsAmounts: showsAmounts)
        let isSorted = shown.column == column
        return Button {
            sort = Self.choosing(column, from: sort, showsAmounts: showsAmounts)
        } label: {
            HStack(spacing: SightSpacing.space1) {
                Text(verbatim: title)
                    .sightType(.caption)
                    .lineLimit(1)
                if isSorted {
                    Image(systemName: ActivityTableHeader.symbol(isAscending: shown.isAscending))
                        .font(.system(size: ActivityLayout.sortGlyph, weight: .semibold))
                        .accessibilityHidden(true)
                        .frameProbe("header.\(column).sorted")
                }
            }
            .foregroundStyle(SightColor.ink3)
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .spoken(ActivitySpoken.header(title, isSorted: isSorted, isAscending: shown.isAscending))
        .accessibilityAddTraits(.isHeader)
        .frameProbe("header.\(column)")
    }

    /// The order after a column's title is chosen: from the order drawn, the other way on the same column, or the new
    /// column its own way. Choosing again reverses what the person sees, even while the order drawn stands in for one
    /// by a column not shown.
    nonisolated static func choosing(
        _ column: ActivitySort.Column,
        from sort: ActivitySort,
        showsAmounts: Bool
    ) -> ActivitySort {
        sort.inForce(showsAmounts: showsAmounts).choosing(column)
    }

    /// The chevron for the way the column runs: up from the least, down from the most (B4's Time, newest first).
    nonisolated static func symbol(isAscending: Bool) -> String {
        isAscending ? "chevron.up" : "chevron.down"
    }
}
