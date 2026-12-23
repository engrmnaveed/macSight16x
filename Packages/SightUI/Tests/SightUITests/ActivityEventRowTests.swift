// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The rows of events that are not connections, and another account's row, in the 4× table (B4; views.md §13.12): the
/// shape of a session start's and a read's row ("—" where a connection has a destination and amounts, "Not a
/// connection"), their place in each order and under each chip, the keys over mixed rows, what VoiceOver reads for
/// them, and the fields of their strips: Who and the sentence alone, and for another account's connection an Account
/// field, and a Port where one is known.
@MainActor
struct ActivityEventRowTests {
    static let timeline = ActivityTableSamples.withEvents
    static let formatter = FixedRendering.formatter
    static let now = ActivitySamples.now

    static func row(_ id: UInt64) throws -> ActivityTableRow {
        try #require(timeline.rows.first { $0.id.rawValue == id }, "no row \(id)")
    }

    nonisolated static let start = 40 as UInt64
    nonisolated static let read = 41 as UInt64
    nonisolated static let other = 42 as UInt64

    static func ids(_ entries: [ActivityTableEntry]) -> [UInt64] {
        entries.compactMap { $0.row?.id.rawValue }
    }

    // MARK: The shape of a row

    @Test func `an event that is not a connection has a dash for its destination and amounts`() throws {
        for id in [Self.start, Self.read] {
            let row = try Self.row(id)
            #expect(!row.isConnection)
            #expect(row.destination.spoken == "\u{2014}" && row.destinationDetail == nil)
            for amount in [row.sent, row.received] {
                #expect(amount == ActivityTableSamples.noAmount)
                #expect(amount.kind == .noValue && amount.text == "\u{2014}" && amount.bytes == nil)
            }
            #expect(row.verdict == .notAConnection && row.verdictText == "Not a connection")
            #expect(row.notice == nil)
        }
        #expect(try Self.row(Self.other).isConnection)
        #expect(ActivityTableSamples.rows.allSatisfy { $0.isConnection })
    }

    /// A dash is not an amount that is not known, and not 0: it is drawn in `ink-3`, like what is not known, but it
    /// is a kind of its own, which a sort and a reading tell apart.
    @Test func `the dash is a kind of amount of its own, in ink-3`() {
        #expect(ActivityAmount.Kind.allCases.contains(.noValue))
        #expect(ActivityAmountCell.ink(.noValue) == SightColor.ink3)
        for kind in [ActivityAmount.Kind.notKnown, .notKnownYet] {
            #expect(ActivityAmountCell.ink(kind) == SightColor.ink3)
        }
        for kind in [ActivityAmount.Kind.exact, .atLeast] {
            #expect(ActivityAmountCell.ink(kind) == SightColor.ink)
        }
    }

    // MARK: Orders

    /// Time: an event stands at its time among the connections.
    @Test func `by time, an event stands at its time`() {
        let drawn = Self.ids(Self.timeline.tableEntries(.all, sort: .newestFirst))
        let times = Self.timeline.rows.map(\.time)
        #expect(drawn.count == Self.timeline.rows.count)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 >= $1 }, "the timeline's rows come newest first")
        // 10:01, 09:58, then another account's at 09:48:10, the hold at 09:40:07, the read at 09:39:55, and so on
        // down to the session start at 09:12:00.
        let order = drawn.filter { [Self.start, Self.read, Self.other, 16, 15, 14, 13, 12, 11].contains($0) }
        #expect(order == [16, 15, Self.other, 14, Self.read, 13, 12, 11, Self.start])
    }

    /// Sent and Received: a dash is last in both directions, as an amount not known is, so a sort by size never
    /// puts an event among the sizes.
    @Test(arguments: [ActivitySort.Column.sent, .received], [false, true])
    func `by an amount, events are last either way`(column: ActivitySort.Column, ascending: Bool) {
        let sort = ActivitySort(column: column, isAscending: ascending)
        let drawn = Self.ids(Self.timeline.tableEntries(.all, sort: sort))
        let events = Set([Self.start, Self.read])
        let tail = drawn.suffix(from: drawn.firstIndex { events.contains($0) } ?? drawn.endIndex)
        #expect(tail.count >= 2 && tail.contains(Self.start) && tail.contains(Self.read))
        // Everything from the first event on is either an event or an amount not known: never an amount.
        for id in tail {
            let row = Self.timeline.rows.first { $0.id.rawValue == id }
            let amount = column == .sent ? row?.sent : row?.received
            #expect(amount?.bytes == nil, "row \(id) has an amount among the dashes")
        }
    }

    /// Verdict: "Not a connection" is the least strict, first when the least strict runs first and last when the
    /// strictest does.
    @Test func `by verdict, events are the least strict`() {
        let strictestFirst = Self.ids(Self.timeline.tableEntries(
            .all, sort: ActivitySort(column: .verdict, isAscending: false)
        ))
        let leastFirst = Self.ids(Self.timeline.tableEntries(
            .all, sort: ActivitySort(column: .verdict, isAscending: true)
        ))
        #expect(Set(leastFirst.prefix(2)) == [Self.start, Self.read])
        #expect(Set(strictestFirst.suffix(2)) == [Self.start, Self.read])
        // Ties go by time, the newest first: the read, then the start.
        #expect(Array(leastFirst.prefix(2)) == [Self.read, Self.start])
    }

    /// Actor: by the Actor column's words, like every row.
    @Test func `by actor, an event sorts by its actor's name with the connections' of the same actor`() {
        let drawn = Self.ids(Self.timeline.tableEntries(.all, sort: ActivitySort(column: .actor, isAscending: true)))
        let names = drawn.compactMap { id in Self.timeline.rows.first { $0.id.rawValue == id }?.who.order }
        #expect(zip(names, names.dropFirst()).allSatisfy { $0.localizedStandardCompare($1) != .orderedDescending })
        let claudeCode = drawn.filter { id in
            Self.timeline.rows.first { $0.id.rawValue == id }?.who.order == "Claude Code"
        }
        #expect(Set(claudeCode).isSuperset(of: [Self.start, Self.read]))
    }

    /// Destination: by the dash's text like every cell, so the events stand together at one end, never among the
    /// destinations.
    @Test(arguments: [false, true])
    func `by destination, the events stand together`(ascending: Bool) {
        let sort = ActivitySort(column: .destination, isAscending: ascending)
        let drawn = Self.ids(Self.timeline.tableEntries(.all, sort: sort))
        let places = [Self.start, Self.read].compactMap { drawn.firstIndex(of: $0) }.sorted()
        #expect(places.count == 2)
        #expect(places[1] - places[0] == 1, "the two events are side by side")
        #expect(places[0] == 0 || places[1] == drawn.count - 1, "at one end")
    }

    // MARK: Chips

    /// Events have no notice, so under a chip that keeps what is worth a look they are left out, and the counts say it.
    @Test func `an event is under All only, and every count says so`() {
        let counts = Self.timeline.counts
        #expect(counts[.all] == Self.timeline.rows.count)
        #expect(counts[.new] == 1 && counts[.heldAndStopped] == 1)
        for filter in [ActivityFilter.new, .heldAndStopped] {
            let kept = Self.ids(Self.timeline.tableEntries(filter, sort: .newestFirst))
            #expect(!kept.contains(Self.start) && !kept.contains(Self.read) && !kept.contains(Self.other), "\(filter)")
        }
        let all = Self.ids(Self.timeline.tableEntries(.all, sort: .newestFirst))
        #expect(all.contains(Self.start) && all.contains(Self.read) && all.contains(Self.other))
    }

    // MARK: Selection and keys

    /// An event is selected as any row is: held by its identity, shown under All, cleared by a chip that leaves it out.
    @Test func `an event is selected like any row, and a chip that leaves it out clears it`() throws {
        let identity = try Self.row(Self.read).id
        #expect(Self.timeline.selected(identity, filter: .all)?.id == identity)
        #expect(Self.timeline.selected(identity, filter: .new) == nil)
        #expect(Self.timeline.selected(identity, filter: .heldAndStopped) == nil)
        let clicked = ActivitySelection.clicking(identity, from: ActivitySelection.State())
        #expect(clicked.selection == identity)
        #expect(ActivitySelection.clicking(identity, from: clicked).selection == nil)
    }

    /// Up and Down move through the rows in the order drawn, events and connections alike, in every order.
    @Test(arguments: ActivitySort.Column.allCases, [false, true])
    func `the keys move over events and connections in the order drawn`(column: ActivitySort.Column, ascending: Bool) {
        let sort = ActivitySort(column: column, isAscending: ascending)
        let order = Self.timeline.keyOrder(.all, sort: sort, showsAmounts: true)
        #expect(order == Self.ids(Self.timeline.tableEntries(.all, sort: sort)).map(ActivityLine.Identity.init))
        #expect(order.count == Self.timeline.rows.count)
        // Down from each row reaches the next one drawn, an event among them, to the last, where it stays.
        var selection: ActivityLine.Identity?
        var visited: [ActivityLine.Identity] = []
        for _ in 0 ... order.count {
            selection = ActivitySelection.moving(.next, from: selection, in: order)
            if let selection, visited.last != selection {
                visited.append(selection)
            }
        }
        #expect(visited == order)
        #expect(ActivitySelection.moving(.previous, from: order.first, in: order) == order.first)
    }

    // MARK: What VoiceOver reads

    /// A row of an event says what it has: when, who, what happened, and "Not a connection". It has no destination and
    /// no amounts, so it says none, rather than a dash or "Sent —".
    @Test func `an event row reads when, who, what and that it is not a connection`() throws {
        let start = try ActivitySpoken.tableRow(Self.row(Self.start), now: Self.now, formatter: Self.formatter)
        #expect(start.label == "9:12:00\u{202F}AM, Claude Code, Started working in acme-api, Not a connection")
        let read = try ActivitySpoken.tableRow(Self.row(Self.read), now: Self.now, formatter: Self.formatter)
        #expect(read.label == "9:39:55\u{202F}AM, Claude Code, Read your AWS credentials file, Not a connection")
        let other = try ActivitySpoken.tableRow(Self.row(Self.other), now: Self.now, formatter: Self.formatter)
        #expect(
            other.label == "9:48:10\u{202F}AM, sync-helper, Exchanged data with an address, "
                + "Another account on this Mac, 192.0.2.17, Sent 12 KB, Received 48 KB, Seen only"
        )
    }

    /// A dash is not a cell that can be cut, so it has no help tag: hovering it says nothing. Every cell of a
    /// connection that can be cut keeps its tag (the fix round's F9).
    @Test func `the dash in an event's Destination carries no help tag`() throws {
        for id in [Self.start, Self.read] {
            let help = try ActivitySpoken.help(Self.row(id))
            #expect(help.destination == nil, "\(id)")
            #expect(help.host == nil)
            let row = try Self.row(id)
            #expect(help.who == row.who.spoken && help.what == row.what.spoken, "the cells that can be cut keep theirs")
            #expect(help.verdict == "Not a connection")
        }
        let other = try ActivitySpoken.help(Self.row(Self.other))
        #expect(other.destination == "Another account on this Mac" && other.host == "192.0.2.17")
    }

    // MARK: The strip's fields

    @Test func `the strip of an event has Who and its sentence alone`() throws {
        for id in [Self.start, Self.read] {
            let fields = try ActivityStripField.fields(Self.row(id))
            #expect(fields.map(\.kind) == [.who], "\(id)")
        }
        let who = try ActivityStripField.fields(Self.row(Self.start))
        #expect(who.first?.title == "Who" && who.first?.spoken == "Claude Code · acme-api")
        let read = try ActivityStripField.fields(Self.row(Self.read))
        #expect(read.first?.spoken == "Claude Code")
        #expect(try Self.row(Self.start).detail.sentence.spoken == "Claude Code started working in acme-api.")
    }

    /// Another account's strip says so in a field of its own, right after Who, and shows the address and a Port.
    @Test func `the strip of another account's connection says whose it is, and its port`() throws {
        let row = try Self.row(Self.other)
        let fields = ActivityStripField.fields(row)
        #expect(fields.map(\.kind) == [.who, .account, .host, .port, .firstSeen, .sent, .received, .verdict])
        let account = try #require(fields.first { $0.kind == .account })
        #expect(account.title == "Account" && account.spoken == "Another account on this Mac")
        let port = try #require(fields.first { $0.kind == .port })
        #expect(port.title == "Port" && port.spoken == "443")
        #expect(fields.first { $0.kind == .host }?.spoken == "192.0.2.17")
        #expect(ActivitySpoken.stripField(account).label == "Account")
        #expect(ActivitySpoken.stripField(account).value == "Another account on this Mac")
        #expect(ActivitySpoken.stripField(port).value == "443")
        // Only the Host has a help tag, whichever fields there are.
        #expect(fields.filter { $0.help != nil }.map(\.kind) == [.host])
    }

    /// A connection whose port is not known has no Port field, and the person's own has no Account: the sample rows
    /// that carry none read as they did.
    @Test func `a connection with no port and no other account has neither field`() throws {
        for row in ActivityTableSamples.rows {
            let kinds = ActivityStripField.fields(row).map(\.kind)
            #expect(!kinds.contains(.port) && !kinds.contains(.account), "\(row.id)")
        }
        let selected = try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
        #expect(
            ActivityStripField.fields(selected).map(\.kind)
                == [.who, .tool, .host, .firstSeen, .sent, .received, .verdict]
        )
    }

    /// The Port field comes right after the Host, in B4's order, for any connection that has one.
    @Test func `the port stands after the host, as B4's strip has it`() throws {
        let selected = try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
        let detail = selected.detail
        let ported = ActivityTableRow(
            id: selected.id, actor: selected.actor, time: selected.time, notice: selected.notice, who: selected.who,
            what: selected.what, destination: selected.destination, destinationDetail: selected.destinationDetail,
            sent: selected.sent, received: selected.received, verdict: selected.verdict,
            verdictText: selected.verdictText,
            detail: ActivityDetail(
                sentence: detail.sentence, who: detail.who, tool: detail.tool, host: detail.host, port: "443",
                firstSeen: detail.firstSeen
            )
        )
        #expect(ActivityStripField.fields(ported).map(\.kind)
            == [.who, .tool, .host, .port, .firstSeen, .sent, .received, .verdict])
    }

    @Test func `the new titles are the frame's`() {
        #expect(ActivityText.fieldPort == "Port") // B4: Port
        #expect(ActivityText.fieldAccount == "Account") // a proposal: B4 draws none
    }
}
