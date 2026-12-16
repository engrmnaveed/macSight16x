// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The activity table at 4× (B4; views.md §13.9): the rows a chip keeps in the order chosen, under a header whose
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
        let entries = timeline.tableEntries(filter, sort: sort)
        let isComplete = ActivityState.of(
            .timeline(timeline), depth: .detail, filter: filter, calendar: formatter.calendar
        ).isComplete
        if scrolls {
            ScrollView(.vertical) {
                content(LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        rows(entries)
                    } header: {
                        ActivityTableHeader(sort: $sort)
                    }
                }, isComplete: isComplete)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            content(VStack(alignment: .leading, spacing: 0) {
                ActivityTableHeader(sort: $sort)
                rows(entries)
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

    private func rows(_ entries: [ActivityTableEntry]) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { place, entry in
            HairlineDivider()
                .frameProbe("row.\(place).line")
            switch entry {
            case let .row(row):
                ActivityTableRowView(row: row, now: timeline.now, place: place)
            case let .gap(gap):
                ActivityTableGapRow(gap: gap, now: timeline.now, place: place)
            }
        }
    }
}

/// The table's columns in B4's places (`.r4`): each subview in its column, at the column's width
/// (`ActivityLayout.tableColumns`), `space-3` apart and `space-3` in from each side, centred in a row at least
/// `minHeight` high. The header and every row lay out with it, so the columns line up.
struct ActivityTableColumns: Layout {
    let minHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? WindowLayout.detailSize(window: WindowLayout.firstSize).width
        let columns = ActivityLayout.tableColumns(width: width)
        let height = zip(subviews, columns).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: max(minHeight, height))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let columns = ActivityLayout.tableColumns(width: bounds.width)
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
/// last first. It is opaque, so rows scroll under it where it sticks.
struct ActivityTableHeader: View {
    @Binding var sort: ActivitySort

    var body: some View {
        ActivityTableColumns(minHeight: SightSize.sizeRowCompact) {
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
            title(ActivityText.columnSent, .sent, alignment: .trailing)
            title(ActivityText.columnReceived, .received, alignment: .trailing)
            title(ActivityText.columnVerdict, .verdict)
        }
        .background(SightColor.surface2)
        .frameProbe("header")
    }

    private func title(_ title: String, _ column: ActivitySort.Column, alignment: Alignment = .leading) -> some View {
        let isSorted = sort.column == column
        return Button {
            sort = sort.choosing(column)
        } label: {
            HStack(spacing: SightSpacing.space1) {
                Text(verbatim: title)
                    .sightType(.caption)
                    .lineLimit(1)
                if isSorted {
                    Image(systemName: ActivityTableHeader.symbol(isAscending: sort.isAscending))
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
        .spoken(ActivitySpoken.header(title, isSorted: isSorted, isAscending: sort.isAscending))
        .frameProbe("header.\(column)")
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
/// not known); the verdict's chip. Words are `body` in `ink`, each name in its style, one line each, cut at the end.
///
/// One element for VoiceOver: its cells in column order (`ActivitySpoken.tableRow`).
struct ActivityTableRowView: View {
    let row: ActivityTableRow
    let now: Date
    /// The row's place in the table, for the frame checks' names.
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        ActivityTableColumns(minHeight: SightSize.sizeRow) {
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            cell(row.what, probe: "what")
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                cell(row.destination, probe: "destination")
                if let detail = row.destinationDetail {
                    cell(detail, style: .dataSmall, ink: SightColor.ink3, probe: "host")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ActivityAmountCell(amount: row.sent)
                .frameProbe("row.\(place).sent")
            ActivityAmountCell(amount: row.received)
                .frameProbe("row.\(place).received")
            ActivityVerdictChip(verdict: row.verdict, text: row.verdictText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).verdict")
        }
        .frameProbe("row.\(place)")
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
            .truncationMode(.tail)
            .frameProbe("row.\(place).\(probe)")
    }
}

/// A Sent or Received cell at the trailing edge of its column: a size in `data` and `ink` with tabular figures (B4:
/// `.num`); "At least 1.2 MB" in `caption` and `ink`, and what is not known in `caption` and `ink-3`, since those are
/// words, which take the text style.
struct ActivityAmountCell: View {
    let amount: ActivityAmount

    var body: some View {
        Text(verbatim: amount.text)
            .sightType(amount.kind == .exact ? .data : .caption)
            .monospacedDigit()
            .foregroundStyle(ActivityAmountCell.ink(amount.kind))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// The color of an amount's words: `ink` for an amount, `ink-3` for one not known.
    static func ink(_ kind: ActivityAmount.Kind) -> Color {
        switch kind {
        case .exact, .atLeast: SightColor.ink
        case .notKnownYet, .notKnown: SightColor.ink3
        }
    }
}

/// The verdict (B4: `.chip`): a chip `ActivityLayout.chipHeight` high with `radius-sm` corners and `space-2` at each
/// side, its glyph and word in `caption`, in the verdict's tone (`ActivityVerdictTone`); with Increase Contrast it
/// gains a `line` outline (`.sight.ic .chip`). "Not a connection" is no chip: its word alone in `caption` and
/// `ink-3`. The glyph is hidden from VoiceOver: the word says the verdict, so it is never told by color or shape
/// alone.
struct ActivityVerdictChip: View {
    let verdict: ActivityTableRow.Verdict
    let text: String

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        if verdict == .notAConnection {
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
        } else {
            let tone = ActivityVerdictTone(verdict)
            let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
            HStack(spacing: SightSpacing.space1) {
                if let symbol = tone.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: ActivityLayout.chipGlyph, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(verbatim: text)
                    .sightType(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(tone.ink)
            .padding(.horizontal, SightSpacing.space2)
            .frame(height: ActivityLayout.chipHeight)
            .background(tone.fill, in: shape)
            .overlay {
                if contrastOverride ?? (contrast == .increased) {
                    shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
                }
            }
        }
    }
}

/// A verdict chip's colors and glyph (B4: `.chip`, `.chip.notice`, `.chip.danger`; design system §4): the passes and
/// "Seen only" neutral, `surface-2` and `ink-2`, a check for a pass and no glyph for "Seen only"; a note in `notice`, a
/// hold in `warn` and a stop in `danger`, each on its soft color, with the glyphs the timeline's leads use.
struct ActivityVerdictTone: Equatable {
    let fill: Color
    let ink: Color
    let symbol: String?

    init(_ verdict: ActivityTableRow.Verdict) {
        switch verdict {
        case .inScope, .allowed:
            (fill, ink, symbol) = (SightColor.surface2, SightColor.ink2, "checkmark")
        case .notDecided, .notAConnection:
            (fill, ink, symbol) = (SightColor.surface2, SightColor.ink2, nil)
        case .new, .noted:
            (fill, ink, symbol) = (SightColor.noticeSoft, SightColor.notice, ActivityLead.symbol(.new))
        case .held, .heldAnswerNotKnown:
            (fill, ink, symbol) = (SightColor.warnSoft, SightColor.warn, ActivityLead.symbol(.held))
        case .stopped, .stoppedByYou:
            (fill, ink, symbol) = (SightColor.dangerSoft, SightColor.danger, ActivityLead.symbol(.stopped))
        }
    }
}

/// A gap's row across the table (views.md §13.8, §13.9): the time it ended in the Time column, then the neutral mark
/// with an ellipsis and its sentence in `body` and `ink-2` across the other columns, at least `size-row` high. One
/// element for VoiceOver: the sentence, then the time.
struct ActivityTableGapRow: View {
    let gap: ActivityGapLine
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        HStack(spacing: SightSpacing.space3) {
            Text(verbatim: formatter.clockTime(gap.time))
                .sightType(.dataSmall)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .frame(width: ActivityLayout.timeColumn, alignment: .leading)
                .frameProbe("row.\(place).time")
            HStack(spacing: ActivityLayout.actorGap) {
                ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)
                Text(verbatim: gap.text)
                    .sightType(ActivityStyle.sentence)
                    .foregroundStyle(SightColor.ink2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).sentence")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .frameProbe("row.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.tableGap(gap, formatter: formatter))
    }
}
