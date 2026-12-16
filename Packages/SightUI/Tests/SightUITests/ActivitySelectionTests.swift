// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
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

    @Test func `a click selects a row, and a click on the selected row clears it`() {
        #expect(ActivitySelection.clicking(Identity(3), from: nil) == Identity(3))
        #expect(ActivitySelection.clicking(Identity(3), from: Identity(5)) == Identity(3), "one row at a time")
        #expect(ActivitySelection.clicking(Identity(3), from: Identity(3)) == nil)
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

    /// Escape clears a selection and says it did; with none, it leaves the key to whatever else would take it (the
    /// lead's ruling D14: otherwise it does nothing in Activity).
    @Test func `the Escape key clears the selection, and says so only when there was one`() {
        #expect(ActivitySelection.escaping(Identity(3)) == ActivitySelection.Escape(selection: nil, handled: true))
        #expect(ActivitySelection.escaping(nil) == ActivitySelection.Escape(selection: nil, handled: false))
    }

    // MARK: Keeping it in view

    /// Down shows the selected row at least; Up shows the entry before it too, so that the row is not under the header
    /// that sticks at the top; the first row shows the top of the table.
    @Test func `the keys keep the selected row in view`() throws {
        typealias Key = ActivityTableEntry.Key
        let gap = try #require(ObservationGap(
            from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 60), reason: .notRunning
        ))
        let entries: [Key] = [.row(Identity(7)), .gap(gap), .row(Identity(2)), .row(Identity(9))]
        #expect(ActivitySelection.revealing(.next, Identity(9), in: entries) == .entry(.row(Identity(9))))
        #expect(ActivitySelection.revealing(.previous, Identity(2), in: entries) == .entry(entries[1]), "the gap")
        #expect(ActivitySelection.revealing(.previous, Identity(9), in: entries) == .entry(.row(Identity(2))))
        #expect(ActivitySelection.revealing(.previous, Identity(7), in: entries) == .top)
        #expect(ActivitySelection.revealing(.next, Identity(7), in: entries) == .entry(.row(Identity(7))))
        #expect(ActivitySelection.revealing(.next, nil, in: entries) == nil, "nothing selected, nothing to show")
        #expect(ActivitySelection.revealing(.previous, Identity(40), in: entries) == nil)
    }
}
