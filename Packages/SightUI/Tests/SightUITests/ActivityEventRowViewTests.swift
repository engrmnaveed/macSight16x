// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The rows of events that are not connections and another account's row, drawn (B4; views.md §13.12): the dash in
/// Destination and the amounts, in `ink-3`; "Not a connection" in the Verdict column; the strip of an event with Who
/// and its sentence alone, and another account's with its Account and its Port; and the explanation of New, which
/// closes whenever no question mark is drawn for it.
@MainActor
struct ActivityEventRowViewTests {
    typealias State = ActivitySelection.State
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    static let timeline = ActivityTableSamples.withEvents

    /// What fits the smallest window above a strip, where the app would scroll the rest (as
    /// `ActivityDetailStripTests.fewer` does): another account's row, the read, the session start and the newest
    /// connection.
    static let few = ActivityTimeline(
        lines: [],
        rows: (
            [ActivityTableSamples.anotherAccount] + ActivityTableSamples.events + ActivityTableSamples.rows.prefix(1)
        ).sorted { ($0.time, $0.id) > ($1.time, $1.id) },
        now: ActivitySamples.now,
        depth: .detail
    )

    /// The place of a row among the entries drawn, newest first.
    static func place(_ id: UInt64) throws -> Int {
        let entries = timeline.tableEntries(.all, sort: .newestFirst)
        return try #require(entries.firstIndex { $0.row?.id.rawValue == id }, "row \(id) is not drawn")
    }

    static func content(
        selection: UInt64? = nil, size: CGSize = ActivityPreviewContent.first
    ) -> some View {
        ActivityPreviewContent.content(
            .timeline(timeline), depth: .detail, size: size, selection: selection.map(ActivityLine.Identity.init)
        )
    }

    // MARK: Rows

    /// The cells an event has are in their columns, as a connection's are; the Destination's second line is not drawn.
    @Test func `an event's row has the dash where a connection has its destination and amounts`() throws {
        let rects = WindowCheck.rects(of: Self.content())
        let reference = try Self.place(ActivityEventRowTests.other)
        for id in [ActivityEventRowTests.start, ActivityEventRowTests.read] {
            let place = try Self.place(id)
            let row = try #require(rects["row.\(place)"])
            #expect(row.height >= 36 - 0.5 && row.height <= 37.5, "an event's row is a row's height")
            for part in ["destination", "sent", "received", "verdict", "who", "what", "time"] {
                #expect(rects["row.\(place).\(part)"] != nil, "\(part) of row \(id)")
            }
            #expect(rects["row.\(place).host"] == nil, "no second line beneath the dash")
            // The same columns as a connection's row.
            for part in ["time", "who", "what", "destination", "sent", "received", "verdict"] {
                let mine = try #require(rects["row.\(place).\(part)"])
                let theirs = try #require(rects["row.\(reference).\(part)"])
                #expect(abs(mine.minX - theirs.minX) <= 0.5 || part == "sent" || part == "received", "\(part)")
                if part == "sent" || part == "received" {
                    #expect(abs(mine.maxX - theirs.maxX) <= 0.5, "\(part) at its column's trailing edge")
                }
            }
        }
    }

    /// Words in `ink-3`: the dash in Destination and in each amount, and "Not a connection" in the Verdict column; an
    /// ordinary connection's destination stays in `ink`.
    @Test(arguments: schemes)
    func `the dashes and the verdict of an event are in ink-3`(scheme: ColorScheme) throws {
        let view = Self.content()
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let background = rgba(.surface1, scheme)
        let place = try Self.place(ActivityEventRowTests.start)
        for name in ["destination", "sent", "received", "verdict"] {
            let part = try #require(rects["row.\(place).\(name)"])
            let inked = mostInked(pixels, in: part, background: background)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink3, scheme), "the event's \(name)")
        }
        let other = try Self.place(ActivityEventRowTests.other)
        let destination = try #require(rects["row.\(other).destination"])
        let inked = mostInked(pixels, in: destination, background: background)
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink, scheme), "another account's destination")
    }

    /// The row says it is another account's in its Destination, over the address alone.
    @Test func `another account's row has the address and no site name`() throws {
        let row = try ActivityEventRowTests.row(ActivityEventRowTests.other)
        #expect(row.destination.spoken == "Another account on this Mac")
        #expect(row.destinationDetail?.spoken == "192.0.2.17")
        #expect(row.who.spoken == "sync-helper" && row.actor == .other)
    }

    // MARK: Strips

    @Test(arguments: [ActivityEventRowTests.start, ActivityEventRowTests.read])
    func `the strip of an event is its sentence and Who`(id: UInt64) throws {
        let rects = WindowCheck.rects(of: Self.content(selection: id))
        #expect(rects["strip"] != nil && rects["strip.mark"] != nil && rects["strip.sentence"] != nil)
        #expect(rects["strip.field.who"] != nil)
        for field in ["tool", "host", "port", "account", "firstSeen", "sent", "received", "verdict"] {
            #expect(rects["strip.field.\(field)"] == nil, "\(field) has no value for an event")
        }
        #expect(rects["strip.question"] == nil, "no \"What is this?\" for an event")
        let who = try #require(rects["strip.field.who"])
        let fields = try #require(rects["strip.fields"])
        #expect(abs(who.minX - fields.minX) <= 0.5 && abs(who.minY - fields.minY) <= 0.5)
        let strip = try #require(rects["strip"])
        #expect(
            abs(strip.maxY - (who.maxY + 12)) <= 0.5,
            "the strip ends under Who: nothing else is drawn (\(strip.maxY), \(who.maxY), \(strip.height))"
        )
    }

    /// Another account's strip: its Account right after Who, its address as Host, then its Port, in B4's four columns.
    @Test func `the strip of another account's connection shows its account, address and port`() throws {
        let rects = WindowCheck.rects(of: Self.content(selection: ActivityEventRowTests.other))
        let fields = try #require(rects["strip.fields"])
        let column = ActivityLayout.stripColumn(width: fields.width)
        let kinds = ["who", "account", "host", "port", "firstSeen", "sent", "received", "verdict"]
        let first = try #require(rects["strip.field.who"])
        for (place, kind) in kinds.enumerated() {
            let (line, slot) = place.quotientAndRemainder(dividingBy: 4)
            let top = line == 0 ? fields.minY : first.maxY + 8
            expectRect(rects, "strip.field.\(kind)", left: fields.minX + CGFloat(slot) * (column + 24), top: top)
        }
        // The Port is a number in `data`, one line, under its title; the Account's words in `body`.
        let port = try #require(rects["strip.field.port"])
        expectRect(rects, "strip.value.port", left: port.minX, top: port.minY + 14, height: 18)
        let account = try #require(rects["strip.field.account"])
        expectRect(rects, "strip.value.account", left: account.minX, top: account.minY + 14, height: 18)
        #expect(rects["strip.question"] == nil, "an app's Allowed has no explanation")
    }

    // MARK: The explanation of New

    /// An open explanation is closed whenever the row shown has no question mark: a row made again without the verdict
    /// New under the same identity, or one that is not an agent's.
    @Test func `the explanation closes when the selected row has no question mark`() {
        let new = ActivityTableSamples.selected
        let plain = ActivityLine.Identity(16)
        let timeline = ActivityTableSamples.timeline
        for (selection, kept) in [(new, true), (plain, false)] {
            let box = SelectionBox(State(selection: selection, isExplaining: true))
            let table = ActivityTableView(
                timeline,
                sort: .constant(.newestFirst),
                selection: Binding { box.state.selection } set: { box.state.selection = $0 },
                isExplaining: Binding { box.state.isExplaining } set: { box.state.isExplaining = $0 }
            ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
            _ = WindowCheck.rects(of: table)
            #expect(box.state == State(selection: selection, isExplaining: kept), "\(selection)")
        }
    }

    /// The same identity made again without the verdict New: the explanation that was open closes with the question
    /// mark, and the selection stays.
    @Test func `a row made again without New closes its explanation and stays selected`() throws {
        let selected = try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
        let again = ActivityTableRow(
            id: selected.id, actor: selected.actor, time: selected.time, notice: nil, who: selected.who,
            what: selected.what, destination: selected.destination, destinationDetail: selected.destinationDetail,
            sent: selected.sent, received: selected.received, verdict: .inScope, verdictText: "In scope",
            detail: selected.detail
        )
        let rows = ActivityTableSamples.rows.map { $0.id == selected.id ? again : $0 }
        let timeline = ActivityTimeline(lines: [], rows: rows, now: ActivitySamples.now, depth: .detail)
        let box = SelectionBox(State(selection: selected.id, isExplaining: true))
        let table = ActivityTableView(
            timeline,
            sort: .constant(.newestFirst),
            selection: Binding { box.state.selection } set: { box.state.selection = $0 },
            isExplaining: Binding { box.state.isExplaining } set: { box.state.isExplaining = $0 }
        ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
        _ = WindowCheck.rects(of: table)
        #expect(box.state == State(selection: selected.id))
    }

    @Test func `the explanation is closed by a rule that never touches the selection`() {
        let selection = ActivityLine.Identity(12)
        // Open, with a question mark drawn: nothing to change.
        #expect(ActivitySelection.offering(State(selection: selection, isExplaining: true), isOffered: true) == nil)
        // Open, with none: closed, the selection kept.
        #expect(ActivitySelection.offering(State(selection: selection, isExplaining: true), isOffered: false)
            == State(selection: selection))
        // Closed, whatever is offered: nothing to change.
        #expect(ActivitySelection.offering(State(selection: selection), isOffered: false) == nil)
        #expect(ActivitySelection.offering(State(), isOffered: false) == nil)
    }

    /// What the table keys the closing on is what the strip offers, never the row's identity: a row made again without
    /// the verdict New under the same identity has the same identity and offers nothing, so the change that closes the
    /// open explanation is a change of the offer. A table keyed on the identity would never see it (the fix round's
    /// F6; the view cannot be driven through a change in a test, so the decision is this rule, which the table and the
    /// strip both call).
    @Test func `a row made again without New under the same identity offers nothing, and the offer is what changes`() {
        let selected = ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected }
        guard let selected else {
            Issue.record("the sample's selected row is gone")
            return
        }
        let again = ActivityTableRow(
            id: selected.id, actor: selected.actor, time: selected.time, notice: nil, who: selected.who,
            what: selected.what, destination: selected.destination, destinationDetail: selected.destinationDetail,
            sent: selected.sent, received: selected.received, verdict: .inScope, verdictText: "In scope",
            detail: selected.detail
        )
        #expect(again.id == selected.id, "the same identity")
        let before = ActivitySelection.offer(of: selected)
        let after = ActivitySelection.offer(of: again)
        #expect(before != nil && after == nil, "New of an agent offers its explanation; the row made again offers none")
        #expect(before != after, "what the table keys on changes with the row")
        // The sequence the table applies: open with the question mark, then the row is made again without New.
        let open = State(selection: selected.id, isExplaining: true)
        #expect(ActivitySelection.offering(open, isOffered: before != nil) == nil)
        #expect(ActivitySelection.offering(open, isOffered: after != nil) == State(selection: selected.id))
        // No row offers nothing, and the strip draws its question mark from the same rule.
        #expect(ActivitySelection.offer(of: nil) == nil)
        #expect(before == ActivityText.explanation(selected.verdict, actor: selected.actor))
    }

    /// Two events a source gave twice have identities of their own (the fix round's F1): one is selected and drawn on
    /// the selection's fill, the other on a row's, and neither is the other.
    @Test(arguments: schemes)
    func `of two twin rows only the selected one is drawn selected`(scheme: ColorScheme) throws {
        let read = try #require(ActivityTableSamples.events.first { $0.id.rawValue == ActivityEventRowTests.read })
        let twin = ActivityTableRow(
            id: ActivityLine.Identity(43), actor: read.actor, time: read.time, notice: nil, who: read.who,
            what: read.what, destination: read.destination, destinationDetail: nil, sent: read.sent,
            received: read.received, verdict: read.verdict, verdictText: read.verdictText, detail: read.detail
        )
        let timeline = ActivityTimeline(
            lines: [], rows: [read, twin] + ActivityTableSamples.rows.prefix(1), now: ActivitySamples.now,
            depth: .detail
        )
        let view = ActivityPreviewContent.content(.timeline(timeline), depth: .detail, selection: read.id)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let first = try #require(rects["row.id.\(read.id.rawValue)"])
        let second = try #require(rects["row.id.43"])
        #expect(first != second)
        expectFill(pixels, at: CGPoint(x: first.minX + 4, y: first.minY + 3), rgba(.accentSoft, scheme), "the selected")
        expectFill(pixels, at: CGPoint(x: second.minX + 4, y: second.minY + 3), rgba(.surface1, scheme), "its twin")
    }

    /// The table leaving the screen closes its explanation, so that it does not open again with the table: the rule the
    /// table applies as it disappears. The selection is the window's and stays until the window clears it.
    @Test func `an explanation open as the table leaves the screen is closed`() {
        let selection = ActivityLine.Identity(12)
        #expect(ActivitySelection.leaving(State(selection: selection, isExplaining: true))
            == State(selection: selection))
        #expect(ActivitySelection.leaving(State(selection: selection)) == nil)
        #expect(ActivitySelection.leaving(State()) == nil)
    }
}
