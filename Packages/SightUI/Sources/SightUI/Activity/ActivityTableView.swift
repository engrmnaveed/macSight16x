// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The activity table at 4× (B4; views.md §13.10): the rows a chip keeps in the order chosen, under a header whose
/// sortable titles are buttons, in one card. The header stays at the top while the rows scroll; the rows are lazy. A
/// gap is a row across the table with its sentence, drawn and not counted, as at 1×. Under a short list of today's
/// rows, shown whole under All with no gap, "That's everything so far today." (F2, Very little).
///
/// It takes prebuilt rows, words nothing and reads no clock: each time is shown through the formatter against the
/// timeline's own moment. Each row reserves no place for a selection or a detail strip yet; those come with the next
/// piece (P7b), which attaches to `ActivityTableRowView`'s identity and to the space under the card.
///
/// The card is one container for VoiceOver, named "Activity table" (B4's `aria-label`); each sortable title is a
/// button that says how the table is sorted by it; each row is one element that reads its cells in column order, from
/// the plain readings. Nothing animates.
public struct ActivityTableView: View {
    private let timeline: ActivityTimeline
    private let filter: ActivityFilter
    @Binding private var sort: ActivitySort

    @Environment(\.activityTimelineScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter

    /// Makes the table, showing what a chip keeps in an order the view keeps.
    public init(_ timeline: ActivityTimeline, filter: ActivityFilter = .all, sort: Binding<ActivitySort>) {
        self.timeline = timeline
        self.filter = filter
        _sort = sort
    }

    public var body: some View {
        if scrolls {
            ScrollView(.vertical) {
                fitted
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            fitted
        }
    }

    /// The table with Sent and Received where the width it is given has room for them, and without them otherwise
    /// (`ActivityLayout.showsAmounts`). The choice reads the same width the columns are laid out in: the width given
    /// inside the scroll view, less the content's insets, which a scroll bar that always shows has already narrowed.
    private var fitted: some View {
        let insets = ActivityLayout.belowChips.leading + ActivityLayout.belowChips.trailing
        let widest = ActivityLayout.amountsRowWidth + insets
        return ViewThatFits(in: .horizontal) {
            table(showsAmounts: true)
                .frame(minWidth: widest, idealWidth: widest, maxWidth: .infinity, alignment: .topLeading)
            table(showsAmounts: false)
        }
    }

    /// The table with the amounts or without them, its rows in the order in force (`ActivitySort.inForce`).
    @ViewBuilder
    private func table(showsAmounts: Bool) -> some View {
        let entries = timeline.tableEntries(filter, sort: sort.inForce(showsAmounts: showsAmounts))
        let isComplete = ActivityState.of(
            .timeline(timeline), depth: .detail, filter: filter, calendar: formatter.calendar
        ).isComplete
        if scrolls {
            content(LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    rows(entries, showsAmounts: showsAmounts)
                } header: {
                    ActivityTableHeader(sort: $sort, showsAmounts: showsAmounts)
                }
            }, isComplete: isComplete)
        } else {
            content(VStack(alignment: .leading, spacing: 0) {
                ActivityTableHeader(sort: $sort, showsAmounts: showsAmounts)
                rows(entries, showsAmounts: showsAmounts)
            }, isComplete: isComplete)
        }
    }

    /// The card around the header and rows, and the closing sentence under it, in the content's insets.
    private func content(_ rows: some View, isComplete: Bool) -> some View {
        VStack(alignment: .leading, spacing: SightSpacing.space3) {
            rows
                .systemCard()
                .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(ActivityText.table)
                .frameProbe("card")
            if isComplete {
                Text(verbatim: ActivityText.complete)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("complete")
            }
        }
        .padding(ActivityLayout.belowChips)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func rows(_ entries: [ActivityTableEntry], showsAmounts: Bool) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { place, entry in
            HairlineDivider()
                .frameProbe("row.\(place).line")
            switch entry {
            case let .row(row):
                ActivityTableRowView(row: row, now: timeline.now, place: place, showsAmounts: showsAmounts)
            case let .gap(gap):
                ActivityTableGapRow(gap: gap, now: timeline.now, place: place)
            }
        }
    }
}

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

/// One row of the table (B4: `.tr.r4.ev`): at least `size-row` high (ruling D7), `space-3` in from each side, its cells
/// in their columns. Time in `data-small` and `ink-2`, with the day beneath in `caption` and `ink-3` when it is not the
/// timeline's day; the actor's mark and its name; the phrase; the destination's title over its host in `data-small`
/// and `ink-3`; each amount at the trailing edge, a size in `data` and `ink`, words in `caption` (`ink-3` for what is
/// not known); the verdict's chip. Words are `body` in `ink`, each name in its style, one line each, cut at the end;
/// the host beneath the destination is cut at its head, so its end, which says whose it is, stays. Every cell that can
/// be cut carries its whole plain reading as its help tag (`ActivitySpoken.help`). While Sent and Received are not
/// shown (`ActivityLayout.showsAmounts`), the row draws the other five cells.
///
/// One element for VoiceOver: its cells in column order, both amounts among them (`ActivitySpoken.tableRow`).
struct ActivityTableRowView: View {
    let row: ActivityTableRow
    let now: Date
    /// The row's place in the table, for the frame checks' names.
    let place: Int
    var showsAmounts = true

    @Environment(\.sightFormatter) private var formatter

    /// Where a cell's words are cut when they do not fit: a host, beneath the destination or in the detail strip's
    /// Host field, at its head, and every other cell at its end.
    nonisolated static func truncation(_ style: ActivityCellText.Style) -> Text.TruncationMode {
        style == .body ? .tail : .head
    }

    var body: some View {
        let help = ActivitySpoken.help(row)
        ActivityTableColumns(minHeight: SightSize.sizeRow, showsAmounts: showsAmounts) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.shownTime(formatter: formatter))
                    .sightType(.dataSmall)
                    .foregroundStyle(SightColor.ink2)
                if let day = row.shownDay(now: now, formatter: formatter) {
                    Text(verbatim: day)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("row.\(place).time")
            HStack(spacing: ActivityLayout.actorGap) {
                ActivityActorMark(actor: row.actor)
                    .frameProbe("row.\(place).mark")
                cell(row.who, probe: "who")
                    .helpTag(help.who)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            cell(row.what, probe: "what")
                .helpTag(help.what)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                cell(row.destination, probe: "destination")
                    .helpTag(help.destination)
                if let detail = row.destinationDetail {
                    cell(detail, style: .dataSmall, ink: SightColor.ink3, probe: "host")
                        .helpTag(help.host)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsAmounts {
                ActivityAmountCell(amount: row.sent)
                    .frameProbe("row.\(place).sent")
                ActivityAmountCell(amount: row.received)
                    .frameProbe("row.\(place).received")
            }
            ActivityVerdictChip(verdict: row.verdict, text: row.verdictText)
                .helpTag(help.verdict)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).verdict")
        }
        .frameProbe("row.\(place)")
        .frameProbe("row.id.\(row.id.rawValue)")
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.tableRow(row, now: now, formatter: formatter))
    }

    private func cell(
        _ words: ActivityCellText,
        style: ActivityCellText.Style = .body,
        ink: Color = SightColor.ink,
        probe: String
    ) -> some View {
        Text(words.text)
            .sightType(ActivityStyle.cell(style))
            .foregroundStyle(ink)
            .lineLimit(1)
            .truncationMode(Self.truncation(style))
            .frameProbe("row.\(place).\(probe)")
    }
}
