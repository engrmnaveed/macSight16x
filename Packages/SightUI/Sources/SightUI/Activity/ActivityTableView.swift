// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The activity table at 4× (B4; views.md §13.10, §13.11): the rows a chip keeps in the order chosen, under a header
/// whose sortable titles are buttons, in one card, and under it, while a row is selected, its detail strip. The header
/// stays at the top while the rows scroll; the rows are lazy. A gap is a row across the table with its sentence, drawn
/// and not counted, as at 1×; it is never selected. Under a short list of today's rows, shown whole under All with no
/// gap, "That's everything so far today." (F2, Very little).
///
/// **Selecting.** One row at a time, held by its identity in `selection` (`ActivitySelection`): a click selects a row
/// and a click on the selected row clears it; while the table holds the keyboard's focus, Up and Down move the
/// selection in the order drawn (`ActivityTimeline.keyOrder`) and bring it wholly into view below the header, and
/// Escape closes an open explanation, then clears the selection (the window answers Escape the same way whatever holds
/// the focus: `MainWindowState.goBackOnEscape()`). The selection survives a sort, a chip and the minute tick, and is
/// written back to none when its row is no longer shown (`ActivitySelection.keeping`). Any change of the selection
/// closes the explanation (`isExplaining`). The strip stays under the rows, which scroll above it and take no more
/// room than they need.
///
/// It takes prebuilt rows, words nothing and reads no clock: each time is shown through the formatter against the
/// timeline's own moment.
///
/// The card is one container for VoiceOver, named "Activity table" (B4's `aria-label`), and one stop for the keyboard;
/// each sortable title is a button that says how the table is sorted by it; each row is one element that reads its
/// cells in column order, from the plain readings, a button that selects it, which says when it is selected. Nothing
/// animates.
public struct ActivityTableView: View {
    private let timeline: ActivityTimeline
    private let filter: ActivityFilter
    @Binding private var sort: ActivitySort
    @Binding private var selection: ActivityLine.Identity?
    @Binding private var isExplaining: Bool

    @Environment(\.activityTimelineScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter
    @FocusState private var isFocused: Bool
    /// The height the table's content takes, once laid out, which the scrolling region takes no more than.
    @State private var contentHeight: CGFloat?

    /// The scroll target that is the top of the table.
    static let top = "activity.table.top"

    /// Makes the table, showing what a chip keeps in an order the view keeps, with the row selected in `selection`
    /// and whether its strip's explanation is open in `isExplaining`.
    public init(
        _ timeline: ActivityTimeline,
        filter: ActivityFilter = .all,
        sort: Binding<ActivitySort>,
        selection: Binding<ActivityLine.Identity?> = .constant(nil),
        isExplaining: Binding<Bool> = .constant(false)
    ) {
        self.timeline = timeline
        self.filter = filter
        _sort = sort
        _selection = selection
        _isExplaining = isExplaining
    }

    /// The selection and the explanation, as the rules read them.
    private var state: ActivitySelection.State {
        ActivitySelection.State(selection: selection, isExplaining: isExplaining)
    }

    /// Sets the selection and the explanation to what a rule left.
    private func apply(_ state: ActivitySelection.State) {
        if selection != state.selection {
            selection = state.selection
        }
        if isExplaining != state.isExplaining {
            isExplaining = state.isExplaining
        }
    }

    public var body: some View {
        let selected = timeline.selected(selection, filter: filter)
        // The strip's cap is made from the room the table view is given: under the chips and the Offline notice.
        GeometryReader { room in
            VStack(alignment: .leading, spacing: 0) {
                if scrolls {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            fitted(isStripShown: selected != nil, proxy: proxy)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(minHeight: leastHeight, maxHeight: contentHeight ?? .infinity)
                    }
                } else {
                    fitted(isStripShown: selected != nil, proxy: nil)
                }
                if let selected {
                    // Laid out before the table, which has its least height kept: a stack that lays out its children by
                    // how flexible they are would offer the strip half of the room first, not the cap's.
                    ActivityDetailStrip(row: selected, available: room.size.height, isExplaining: $isExplaining)
                        .padding(ActivityLayout.aroundStrip)
                        .layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onChange(of: selected?.id, initial: true) { _, shown in
            if let kept = ActivitySelection.keeping(state, shown: shown) {
                apply(kept)
            }
        }
        // An explanation stays open only while a question mark is drawn for it: a row made again without New under
        // its identity closes it, and so does the table leaving the screen (views.md §13.12). The change is keyed on
        // what the strip offers (`ActivitySelection.offer(of:)`), never on the row's identity, which a row made again
        // keeps.
        .onChange(of: ActivitySelection.offer(of: selected), initial: true) { _, offer in
            if let closed = ActivitySelection.offering(state, isOffered: offer != nil) {
                apply(closed)
            }
        }
        .onDisappear {
            if let closed = ActivitySelection.leaving(state) {
                apply(closed)
            }
        }
    }

    /// The least height the scrolling table is given: its header and five rows (`ActivityLayout.tableMinimum`), or all
    /// it has where that is less. The strip, which the room is offered to first, takes what is left.
    private var leastHeight: CGFloat {
        min(ActivityLayout.tableMinimum, contentHeight ?? ActivityLayout.tableMinimum)
    }

    /// The table with Sent and Received where the width it is given has room for them, and without them otherwise
    /// (`ActivityLayout.showsAmounts`). The choice reads the same width the columns are laid out in: the width given
    /// inside the scroll view, less the content's insets, which a scroll bar that always shows has already narrowed.
    private func fitted(isStripShown: Bool, proxy: ScrollViewProxy?) -> some View {
        let insets = ActivityLayout.belowChips.leading + ActivityLayout.belowChips.trailing
        let widest = ActivityLayout.amountsRowWidth + insets
        return ViewThatFits(in: .horizontal) {
            table(showsAmounts: true, isStripShown: isStripShown, proxy: proxy)
                .frame(minWidth: widest, idealWidth: widest, maxWidth: .infinity, alignment: .topLeading)
            table(showsAmounts: false, isStripShown: isStripShown, proxy: proxy)
        }
        .id(Self.top)
    }

    /// The table with the amounts or without them, its rows in the order in force (`ActivitySort.inForce`), and the
    /// keys that move the selection in that order.
    @ViewBuilder
    private func table(showsAmounts: Bool, isStripShown: Bool, proxy: ScrollViewProxy?) -> some View {
        let entries = timeline.tableEntries(filter, sort: sort.inForce(showsAmounts: showsAmounts))
        let isComplete = ActivityState.of(
            .timeline(timeline), depth: .detail, filter: filter, calendar: formatter.calendar
        ).isComplete
        let place = Placement(
            entries: entries,
            showsAmounts: showsAmounts,
            isComplete: isComplete,
            isStripShown: isStripShown,
            proxy: proxy
        )
        if scrolls {
            content(LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    rows(entries, showsAmounts: showsAmounts)
                } header: {
                    ActivityTableHeader(sort: $sort, showsAmounts: showsAmounts)
                }
            }, place)
        } else {
            content(VStack(alignment: .leading, spacing: 0) {
                ActivityTableHeader(sort: $sort, showsAmounts: showsAmounts)
                rows(entries, showsAmounts: showsAmounts)
            }, place)
        }
    }

    /// What the card around the rows is drawn with: the entries in the order drawn, and whether the amounts are shown,
    /// which the keys' order follows; whether the closing sentence and the strip are shown; and where to scroll, when
    /// the table scrolls.
    private struct Placement {
        let entries: [ActivityTableEntry]
        let showsAmounts: Bool
        let isComplete: Bool
        let isStripShown: Bool
        let proxy: ScrollViewProxy?
    }

    /// Answers a key by the selection's rules (`ActivitySelection.answering`), in the order the rows are drawn
    /// (`ActivityTimeline.keyOrder`); after Up or Down, brings the row into view. A key that did nothing is left to
    /// whatever else would take it.
    private func answer(_ key: ActivitySelection.Key, _ place: Placement) -> KeyPress.Result {
        let drawn = timeline.keyOrder(filter, sort: sort, showsAmounts: place.showsAmounts)
        let answer = ActivitySelection.answering(key, state, drawn: drawn)
        apply(answer.state)
        if answer.handled, case .move = key, let proxy = place.proxy {
            reveal(ActivitySelection.revealing(answer.state.selection, in: place.entries.map(\.id)), proxy: proxy)
        }
        return answer.handled ? .handled : .ignored
    }

    /// Scrolls to each target in turn, each no more than it needs: the selected row, then on the next turn, once the
    /// first has moved the rows, the entry above it or the top (the lead's ruling F2).
    private func reveal(_ targets: [ActivitySelection.Reveal], proxy: ScrollViewProxy) {
        guard let first = targets.first else { return }
        Self.scroll(to: first, proxy: proxy)
        let rest = Array(targets.dropFirst())
        Task { @MainActor in
            for target in rest {
                Self.scroll(to: target, proxy: proxy)
            }
        }
    }

    private static func scroll(to target: ActivitySelection.Reveal, proxy: ScrollViewProxy) {
        switch target {
        case .top: proxy.scrollTo(top, anchor: .top)
        case let .entry(key): proxy.scrollTo(key)
        }
    }

    /// The card around the header and rows, and the closing sentence under it, in the content's insets; with the
    /// strip shown under them, nothing below, the strip's own space standing between. The card is the table's one stop
    /// for the keyboard, where Up, Down and Escape act on the selection.
    private func content(_ rows: some View, _ place: Placement) -> some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous)
        return VStack(alignment: .leading, spacing: SightSpacing.space3) {
            rows
                .systemCard()
                .clipShape(shape)
                .contentShape(.focusEffect, shape)
                .focusable(true, interactions: .edit)
                .focused($isFocused)
                .onKeyPress(.upArrow) { answer(.move(.previous), place) }
                .onKeyPress(.downArrow) { answer(.move(.next), place) }
                .onKeyPress(.escape) { answer(.escape, place) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(ActivityText.table)
                .frameProbe("card")
            if place.isComplete {
                Text(verbatim: ActivityText.complete)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("complete")
            }
        }
        .padding(place.isStripShown ? ActivityLayout.aboveStrip : ActivityLayout.belowChips)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func rows(_ entries: [ActivityTableEntry], showsAmounts: Bool) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { place, entry in
            VStack(alignment: .leading, spacing: 0) {
                HairlineDivider()
                    .frameProbe("row.\(place).line")
                switch entry {
                case let .row(row):
                    ActivityTableRowView(
                        row: row,
                        now: timeline.now,
                        place: place,
                        showsAmounts: showsAmounts,
                        isSelected: row.id == selection
                    ) {
                        apply(ActivitySelection.clicking(row.id, from: state))
                        isFocused = true
                    }
                case let .gap(gap):
                    ActivityTableGapRow(gap: gap, now: timeline.now, place: place)
                }
            }
        }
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
/// Selected (B4: `.tr.sel`), the row is drawn on `accent-soft`, an agent's or a bot's tile on `surface-1` so that it
/// stays apart from the fill, and the host beneath the destination in `ink-2`; a click selects it, or clears it when it
/// is selected (`onSelect`).
///
/// One element for VoiceOver: its cells in column order, both amounts among them (`ActivitySpoken.tableRow`); a
/// button that selects the row, which says when it is selected (`ActivitySpoken.rowTraits`).
struct ActivityTableRowView: View {
    let row: ActivityTableRow
    let now: Date
    /// The row's place in the table, for the frame checks' names.
    let place: Int
    var showsAmounts = true
    var isSelected = false
    /// What a click on the row, or VoiceOver's action, does: selects it, or clears it when it is selected.
    var onSelect: (() -> Void)?

    @Environment(\.sightFormatter) private var formatter

    /// Where a cell's words are cut when they do not fit: a host, beneath the destination or in the detail strip's
    /// Host field, at its head, and every other cell at its end.
    nonisolated static func truncation(_ style: ActivityCellText.Style) -> Text.TruncationMode {
        switch style {
        case .body, .caption, .title, .heading: .tail
        case .dataSmall, .data: .head
        }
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
                ActivityActorMark(actor: row.actor, isOnSelection: isSelected)
                    .frameProbe("row.\(place).mark")
                cell(row.who, probe: "who")
                    .helpTag(help.who)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            cell(row.what, probe: "what")
                .helpTag(help.what)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                // An event that is not a connection has a dash here, in `ink-3` (B4), and nothing beneath it.
                cell(row.destination, ink: row.isConnection ? SightColor.ink : SightColor.ink3, probe: "destination")
                    .helpTag(help.destination)
                if let detail = row.destinationDetail {
                    cell(detail, style: .dataSmall, ink: isSelected ? SightColor.ink2 : SightColor.ink3, probe: "host")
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
        .background(isSelected ? SightColor.accentSoft : .clear)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?() }
        .frameProbe("row.\(place)")
        .frameProbe("row.id.\(row.id.rawValue)")
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.tableRow(row, now: now, formatter: formatter))
        .accessibilityAddTraits(ActivitySpoken.rowTraits(isSelected: isSelected))
        .accessibilityAction { onSelect?() }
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
