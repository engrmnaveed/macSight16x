// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The 4× table's selection (B4; views.md §13.11; the lead's ruling D14): one row at a time, held by the row's
/// identity, so it survives a sort, a chip and a tick, and clears when its row is no longer shown; a click selects and
/// a click on the selected row clears; Up and Down move it in the order drawn and keep it in view; Escape clears it. A
/// gap's row is never selected.
struct ActivitySelectionTests {
    typealias Identity = ActivityLine.Identity

    static func ids(_ raw: [UInt64]) -> [Identity] {
        raw.map(Identity.init)
    }

    // MARK: A click

    typealias State = ActivitySelection.State

    @Test func `a click selects a row, and a click on the selected row clears it`() {
        #expect(ActivitySelection.clicking(Identity(3), from: State()) == State(selection: Identity(3)))
        #expect(
            ActivitySelection.clicking(Identity(3), from: State(selection: Identity(5), isExplaining: true))
                == State(selection: Identity(3)),
            "one row at a time, and the other row's explanation closes"
        )
        #expect(ActivitySelection.clicking(Identity(3), from: State(selection: Identity(3))) == State())
    }

    // MARK: Up and Down

    @Test func `the arrow keys move the selection one row in the order drawn`() {
        let drawn = Self.ids([7, 2, 9, 4])
        #expect(ActivitySelection.moving(.next, from: Identity(2), in: drawn) == Identity(9))
        #expect(ActivitySelection.moving(.previous, from: Identity(2), in: drawn) == Identity(7))
        #expect(ActivitySelection.moving(.previous, from: Identity(4), in: drawn) == Identity(9))
    }

    @Test func `at an end the selection stays, never wrapping round`() {
        let drawn = Self.ids([7, 2, 9])
        #expect(ActivitySelection.moving(.previous, from: Identity(7), in: drawn) == Identity(7))
        #expect(ActivitySelection.moving(.next, from: Identity(9), in: drawn) == Identity(9))
    }

    @Test func `with nothing selected, Down selects the first row drawn and Up the last`() {
        let drawn = Self.ids([7, 2, 9])
        #expect(ActivitySelection.moving(.next, from: nil, in: drawn) == Identity(7))
        #expect(ActivitySelection.moving(.previous, from: nil, in: drawn) == Identity(9))
        #expect(ActivitySelection.moving(.next, from: nil, in: []) == nil, "no row, nothing to select")
        #expect(ActivitySelection.moving(.previous, from: nil, in: []) == nil)
    }

    /// A selection whose row is not drawn (the moment between a change and its clearing) moves as if none were.
    @Test func `a selection that is not drawn moves as if there were none`() {
        let drawn = Self.ids([7, 2, 9])
        #expect(ActivitySelection.moving(.next, from: Identity(40), in: drawn) == Identity(7))
        #expect(ActivitySelection.moving(.previous, from: Identity(40), in: drawn) == Identity(9))
    }

    /// The order Up and Down follow is the order drawn: the same rows sorted another way move another way, and a gap
    /// is never among the rows a selection can move to.
    @Test func `the keys follow the sort, and pass over the gaps`() {
        let rows = ActivityTableSamples.rows
        let timeline = ActivityTableSamples.timeline
        let newest = ActivitySelection.drawn(timeline.tableEntries(.all, sort: .newestFirst))
        let oldest = ActivitySelection.drawn(
            timeline.tableEntries(.all, sort: ActivitySort(column: .time, isAscending: true))
        )
        #expect(newest == rows.map(\.id))
        #expect(oldest == newest.reversed())
        #expect(newest.count == rows.count, "the gap is not among them")
        #expect(timeline.tableEntries(.all, sort: .newestFirst).contains { $0.isGap }, "though it is drawn")
        let second = newest[1]
        #expect(ActivitySelection.moving(.next, from: second, in: newest) == newest[2])
        #expect(ActivitySelection.moving(.next, from: second, in: oldest) == newest[0])
    }

    // MARK: What is shown

    /// The selection survives a sort, a chip that keeps its row and a tick that makes the rows again under the same
    /// identities, and clears when its row is no longer shown: a chip that leaves it out, or a page without it.
    @Test func `the selection lasts while its row is shown, and only then`() throws {
        let timeline = ActivityTableSamples.timeline
        let new = try #require(ActivityTableSamples.rows.first { $0.notice == .new })
        let plain = try #require(ActivityTableSamples.rows.first { $0.notice == nil })
        #expect(timeline.selected(new.id, filter: .all) == new)
        #expect(timeline.selected(new.id, filter: .new) == new, "a chip that keeps the row")
        #expect(timeline.selected(plain.id, filter: .new) == nil, "a chip that leaves it out")
        #expect(timeline.selected(plain.id, filter: .heldAndStopped) == nil)
        #expect(timeline.selected(nil, filter: .all) == nil)
        #expect(timeline.selected(Identity(4000), filter: .all) == nil, "a row no longer in the page")
        // A tick: the rows made again, the same identities, in another order.
        let again = ActivityTimeline(
            lines: [], rows: timeline.rows.reversed(), now: timeline.now.addingTimeInterval(60), depth: .detail,
            gaps: timeline.gaps
        )
        #expect(again.selected(new.id, filter: .all) == new)
        // A chip whose rows are gone gives way to All, so the row it showed under All is still shown.
        let none = ActivityTimeline(
            lines: [], rows: timeline.rows.filter { $0.notice == nil }, now: timeline.now, depth: .detail
        )
        #expect(none.selected(plain.id, filter: .new) == plain)
    }

    // MARK: Escape

    /// Escape closes an open explanation first and leaves the selection; the next Escape clears the selection; with
    /// neither, it leaves the key to whatever else would take it (the lead's rulings D14 and F7).
    @Test func `the Escape key closes the explanation first, then clears the selection`() {
        let explaining = State(selection: Identity(3), isExplaining: true)
        let first = ActivitySelection.escaping(explaining)
        #expect(first == ActivitySelection.Answer(state: State(selection: Identity(3)), handled: true))
        let second = ActivitySelection.escaping(first.state)
        #expect(second == ActivitySelection.Answer(state: State(), handled: true))
        #expect(ActivitySelection.escaping(State()) == ActivitySelection.Answer(state: State(), handled: false))
    }

    /// The table's own answer to its keys, which its key handlers apply (the review's mutation U7b): Escape as the
    /// window's, Up and Down in the order drawn, closing an open explanation; a move with no row drawn left alone.
    @Test func `the table answers its keys by the same rules`() {
        let drawn = Self.ids([7, 2, 9])
        let explaining = State(selection: Identity(2), isExplaining: true)
        #expect(ActivitySelection.answering(.escape, explaining, drawn: drawn).state == State(selection: Identity(2)))
        let cleared = ActivitySelection.answering(.escape, State(selection: Identity(2)), drawn: drawn)
        #expect(cleared == ActivitySelection.Answer(state: State(), handled: true), "the table's Escape clears it")
        #expect(!ActivitySelection.answering(.escape, State(), drawn: drawn).handled)
        let down = ActivitySelection.answering(.move(.next), explaining, drawn: drawn)
        #expect(down == ActivitySelection.Answer(state: State(selection: Identity(9)), handled: true))
        let upward = ActivitySelection.answering(.move(.previous), State(), drawn: drawn)
        #expect(upward.state == State(selection: Identity(9)) && upward.handled)
        let none = ActivitySelection.answering(.move(.next), State(selection: Identity(2)), drawn: [])
        #expect(none == ActivitySelection.Answer(state: State(selection: Identity(2)), handled: false))
    }

    /// A selection whose row is no longer shown is written back to none, its explanation closed; one that is shown, or
    /// no selection, is left as it is.
    @Test func `a selection whose row is not shown is written back to none`() {
        #expect(ActivitySelection.keeping(State(selection: Identity(3), isExplaining: true), shown: nil) == State())
        #expect(ActivitySelection.keeping(State(selection: Identity(3)), shown: Identity(3)) == nil)
        #expect(ActivitySelection.keeping(State(), shown: nil) == nil)
    }

    // MARK: Keeping it in view

    /// After a key, the row is brought wholly into view, scrolling no more than it needs, then the entry above it, or
    /// the top of the table for the first entry, so that wherever the table was scrolled to, the row is in view and
    /// never under the header that sticks at the top (the lead's ruling F2).
    @Test func `the keys bring the selected row into view, below the header`() throws {
        typealias Key = ActivityTableEntry.Key
        let gap = try #require(ObservationGap(
            from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 60), reason: .notRunning
        ))
        let entries: [Key] = [.row(Identity(7)), .gap(gap), .row(Identity(2)), .row(Identity(9))]
        let reveal = { (row: UInt64) in ActivitySelection.revealing(Identity(row), in: entries) }
        #expect(reveal(9) == [.entry(.row(Identity(9))), .entry(entries[2])], "then the row above it")
        #expect(reveal(2) == [.entry(.row(Identity(2))), .entry(entries[1])], "then the gap above it")
        #expect(reveal(7) == [.entry(.row(Identity(7))), .top], "then the top of the table")
        #expect(ActivitySelection.revealing(nil, in: entries).isEmpty, "nothing selected, nothing to show")
        #expect(ActivitySelection.revealing(Identity(40), in: entries).isEmpty)
    }

    // MARK: At the view

    /// Rows with notices, newest first, to sort and filter: three New, two plain, one stopped.
    static let mixed: ActivityTimeline = {
        let notices: [ActivityLine.Notice?] = [.new, nil, .new, .stopped, nil, .new]
        let rows = notices.enumerated().map { place, notice in
            let row = ActivitySortTests.row(
                UInt64(place + 1), secondsAgo: Double(place + 1) * 60, who: ["Zed", "Bob", "Ann"][place % 3],
                sent: UInt64(1000 * ((place * 7) % 5 + 1))
            )
            return ActivityTableRow(
                id: row.id, actor: row.actor, time: row.time, notice: notice, who: row.who, what: row.what,
                destination: row.destination, destinationDetail: row.destinationDetail, sent: row.sent,
                received: row.received, verdict: row.verdict, verdictText: row.verdictText, detail: row.detail
            )
        }
        return ActivityTimeline(lines: [], rows: rows, now: ActivitySamples.now, depth: .detail)
    }()

    /// The rows' identities in the order the table draws them, read from where each was laid out.
    @MainActor
    static func drawnOrder(_ timeline: ActivityTimeline, filter: ActivityFilter, sort: ActivitySort) -> [Identity] {
        let table = ActivityTableView(timeline, filter: filter, sort: .constant(sort))
            .environment(\.activityTimelineScrolls, false)
            .frame(width: ActivityPreviewContent.first.width)
        let rects = WindowCheck.rects(of: table)
        return timeline.rows.compactMap { row in rects["row.id.\(row.id.rawValue)"].map { (row.id, $0.minY) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// The keys move in the order the table draws, under a sort and under a chip, never in the order the rows came
    /// in (the review's mutation U6).
    @MainActor
    @Test func `the keys move in the order drawn, under a sort and a chip`() {
        let timeline = Self.mixed
        for (filter, sort) in [
            (ActivityFilter.all, ActivitySort(column: .actor, isAscending: true)),
            (.new, ActivitySort(column: .sent, isAscending: false)),
            (.new, ActivitySort(column: .time, isAscending: true)),
        ] {
            let keys = timeline.keyOrder(filter, sort: sort, showsAmounts: true)
            #expect(keys == Self.drawnOrder(timeline, filter: filter, sort: sort), "\(filter), \(sort)")
            #expect(keys != timeline.rows.filter { filter.includes($0.notice) }.map(\.id), "not the order they came")
        }
        #expect(timeline.keyOrder(.new, sort: .newestFirst, showsAmounts: true).count == 3, "the chip's rows only")
    }

    /// The table writes a selection whose row has left back to none, and closes its explanation (the review's
    /// mutation U9): a chip that leaves the row out, or a page without it.
    @MainActor
    @Test func `the table writes a selection whose row has left back to none`() {
        for (filter, selection) in [(ActivityFilter.new, Identity(2)), (.all, Identity(4000))] {
            let box = SelectionBox(State(selection: selection, isExplaining: true))
            let table = ActivityTableView(
                Self.mixed,
                filter: filter,
                sort: .constant(.newestFirst),
                selection: Binding { box.state.selection } set: { box.state.selection = $0 },
                isExplaining: Binding { box.state.isExplaining } set: { box.state.isExplaining = $0 }
            ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
            _ = WindowCheck.rects(of: table)
            #expect(box.state == State(), "\(filter)")
        }
        let shown = SelectionBox(State(selection: Identity(1)))
        let table = ActivityTableView(
            Self.mixed,
            sort: .constant(.newestFirst),
            selection: Binding { shown.state.selection } set: { shown.state.selection = $0 },
            isExplaining: Binding { shown.state.isExplaining } set: { shown.state.isExplaining = $0 }
        ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
        _ = WindowCheck.rects(of: table)
        #expect(shown.state == State(selection: Identity(1)), "a shown row stays selected")
    }
}

/// A selection a test's binding writes to.
@MainActor
final class SelectionBox {
    var state: ActivitySelection.State

    init(_ state: ActivitySelection.State) {
        self.state = state
    }
}
