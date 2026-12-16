// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The 4× table's rows for events that are not connections, and another account's row, as the feed makes them from the
/// sample day (views.md §13.12): a row for each session start and each read, with the words of `EventRow`, an identity
/// of its own, made once; the copy guide's whole timeline among the rows at 4×; another account's row with its address
/// and no site name, and a strip that says whose it is.
@MainActor
struct ActivityEventRowFeedTests {
    typealias Demo = ActivityDemoTests

    /// A feed over the sample day with every source the app's demo mode gives: connections, session starts and reads.
    static func feed(
        reads: Bool = true,
        starts: Bool = true,
        clock: ActivityFeedTests.Clock = ActivityFeedTests.Clock(Demo.scenario.now)
    ) throws -> ActivityFeed {
        let activity = try Demo.activity()
        return ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { starts ? activity.sessionStarts(through: $0) : [] },
                sensitiveReads: { reads ? activity.sensitiveReads(through: $0) : [] }
            ),
            context: Demo.context,
            now: { clock.now }
        )
    }

    static func table(_ feed: ActivityFeed, depth: Depth = .detail) async throws -> ActivityTimeline {
        try #require(await ActivityTableFeedTests.read(feed, depth: depth))
    }

    static func events(_ timeline: ActivityTimeline) -> [ActivityTableRow] {
        timeline.rows.filter { !$0.isConnection }
    }

    /// A row as the guide's timeline prints it: its clock time and the words beside the actor.
    static func printed(_ row: ActivityTableRow) -> String {
        Demo.formatter.clockTime(row.time) + " " + row.who.spoken + " | " + row.what.spoken + " | "
            + row.destination.spoken + " | " + row.sent.text + " | " + row.received.text + " | " + row.verdictText
    }

    // MARK: What the references draw

    /// `ActivityTableSamples` (`SightUI`, `ActivityTablePreviews.swift`) draws the rows the references show, put
    /// together from parts, since `SightUI` words nothing. This test pins the strings the feed makes for the same three
    /// rows, field by field, in US English at the sample day's 10:02, so that the previews, the references and
    /// views.md §13.12 cannot drift from what the app draws: when this changes, change `ActivityTableSamples.events`
    /// and `.anotherAccount`, record the four `activity-4x-events*` and `activity-4x-other-account*` references
    /// again, and say so in §13.12.
    @Test func `the feed's strings for the rows the references draw`() async throws {
        let table = try await Self.table(Self.feed())
        let formatter = SightFormatter(
            locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
        func strings(_ row: ActivityTableRow) -> [String] {
            let spoken = ActivitySpoken.tableRow(row, now: Demo.scenario.now, formatter: formatter).label
            return [
                row.shownTime(formatter: formatter), row.who.spoken, row.what.spoken, row.destination.spoken,
                row.destinationDetail?.spoken ?? "-", row.sent.text, row.received.text, row.verdictText,
                row.detail.who.spoken, row.detail.account?.spoken ?? "-", row.detail.host?.spoken ?? "-",
                row.detail.port ?? "-", row.detail.firstSeen ?? "-", row.detail.sentence.spoken, spoken,
            ]
        }
        let start = try #require(table.rows.first { $0.what.spoken == "Started working in acme-api" })
        let read = try #require(table.rows.first { $0.what.spoken == "Read your AWS credentials file" })
        let other = try #require(table.rows.first { $0.who.spoken == "sync-helper" })
        let nbsp = "\u{202F}"
        #expect(strings(start) == [
            "9:12:00\(nbsp)AM", "Claude Code", "Started working in acme-api", "\u{2014}", "-", "\u{2014}", "\u{2014}",
            "Not a connection", "Claude Code · acme-api", "-", "-", "-", "-",
            "Claude Code started working in acme-api.",
            "9:12:00\(nbsp)AM, Claude Code, Started working in acme-api, Not a connection",
        ])
        #expect(strings(read) == [
            "9:39:55\(nbsp)AM", "Claude Code", "Read your AWS credentials file", "\u{2014}", "-", "\u{2014}",
            "\u{2014}", "Not a connection", "Claude Code", "-", "-", "-", "-",
            "Claude Code read your AWS credentials file.",
            "9:39:55\(nbsp)AM, Claude Code, Read your AWS credentials file, Not a connection",
        ])
        #expect(strings(other) == [
            "9:48:10\(nbsp)AM", "sync-helper", "Exchanged data with an address", "Another account on this Mac",
            "192.0.2.17", "12 KB", "48 KB", "Allowed", "sync-helper", "Another account on this Mac", "192.0.2.17",
            "443", "Seen before",
            "sync-helper sent 12 KB to an address Sight doesn't recognize (192.0.2.17) and received 48 KB.",
            "9:48:10\(nbsp)AM, sync-helper, Exchanged data with an address, Another account on this Mac, 192.0.2.17, "
                + "Sent 12 KB, Received 48 KB, Allowed",
        ])
    }

    // MARK: The rows

    @Test func `each session start and the read of the credentials file is a row, newest first`() async throws {
        let table = try await Self.table(Self.feed())
        let events = Self.events(table)
        #expect(events.map(Self.printed) == [
            "09:39 Claude Code | Read your AWS credentials file | \u{2014} | \u{2014} | \u{2014} | Not a connection",
            "09:12 Claude Code | Started working in acme-api | \u{2014} | \u{2014} | \u{2014} | Not a connection",
            "08:47 Cursor | Started working in storefront-web | \u{2014} | \u{2014} | \u{2014} | Not a connection",
            "08:05 Codex | Started working in infra-scripts | \u{2014} | \u{2014} | \u{2014} | Not a connection",
        ])
        let times = table.rows.map(\.time)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 >= $1 }, "among the connections, newest first")
        for row in events {
            #expect(row.actor == .agent && row.notice == nil && row.destinationDetail == nil)
            #expect(row.sent.kind == .noValue && row.received.kind == .noValue && row.sent.bytes == nil)
            #expect(row.verdict == .notAConnection)
            #expect(ActivityStripField.fields(row).map(\.kind) == [.who])
        }
    }

    /// The strip's words: Who, with the project for a start, and the guide's sentence.
    @Test func `the strip of an event has Who and the guide's sentence`() async throws {
        let table = try await Self.table(Self.feed())
        let rows = Self.events(table)
        let strips = rows.map { "\($0.detail.who.spoken) | \($0.detail.sentence.spoken)" }
        #expect(strips == [
            "Claude Code | Claude Code read your AWS credentials file.",
            "Claude Code · acme-api | Claude Code started working in acme-api.",
            "Cursor · storefront-web | Cursor started working in storefront-web.",
            "Codex · infra-scripts | Codex started working in infra-scripts.",
        ])
        for row in rows {
            #expect(row.detail.tool == nil && row.detail.host == nil && row.detail.port == nil)
            #expect(row.detail.account == nil && row.detail.firstSeen == nil)
        }
    }

    /// Names are drawn from their places, never found: the Actor and the project in a phrase are names, the dashes are
    /// not (`§12.3`).
    @Test func `the names of an event's row are drawn from their places`() async throws {
        let table = try await Self.table(Self.feed())
        let start = try #require(Self.events(table).first { $0.what.spoken == "Started working in acme-api" })
        func names(_ cell: ActivityCellText) -> [String] {
            cell.text.runs.compactMap { $0[ActivityNameRun.self] == nil ? nil : String(cell.text[$0.range].characters) }
        }
        #expect(names(start.who) == ["Claude Code"])
        #expect(names(start.what) == ["acme-api"])
        #expect(names(start.destination).isEmpty)
        #expect(names(start.detail.who) == ["Claude Code", "acme-api"])
    }

    // MARK: Identity and cost

    /// An event's identity is its own, held while the feed lives: the same after a read at a later moment, and never a
    /// burst's.
    @Test func `an event keeps an identity of its own across reads`() async throws {
        let clock = ActivityFeedTests.Clock(Demo.scenario.now)
        let feed = try Self.feed(clock: clock)
        let first = try await Self.table(feed)
        let ids = Self.events(first).map(\.id)
        #expect(Set(ids).count == 4)
        #expect(ids.allSatisfy { $0.rawValue >= ActivityWording.firstEventIdentity })
        let bursts = Set(first.rows.filter(\.isConnection).map(\.id))
        #expect(bursts.isDisjoint(with: ids))
        #expect(bursts.allSatisfy { $0.rawValue < ActivityWording.firstEventIdentity })
        clock.set(Demo.scenario.now.addingTimeInterval(120))
        feed.refresh()
        await feed.settle()
        let second = try #require(ActivityTableFeedTests.timeline(feed))
        #expect(Self.events(second).map(\.id) == ids)
        #expect(Set(second.rows.map(\.id)).count == second.rows.count, "every row has an identity of its own")
    }

    @Test func `an event is made once, and again only when it changes`() async throws {
        let moment = Demo.scenario.now
        let activity = try Demo.activity()
        let flag = Flag()
        let first = try #require(activity.sessionStarts(through: moment).first)
        let changed = try SessionStart(
            subject: first.subject, project: .known(ObservedString("other-api")), start: first.start
        )
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { now in
                    activity.sessionStarts(through: now).map { flag.isSet && $0 == first ? changed : $0 }
                },
                sensitiveReads: { activity.sensitiveReads(through: $0) }
            ),
            context: Demo.context,
            now: { moment }
        )
        let before = try await Self.table(feed)
        #expect(feed.eventsWorded == 4)
        feed.refresh()
        await feed.settle()
        #expect(feed.eventsWorded == 4, "read again, no event is made again")
        flag.set()
        feed.refresh()
        await feed.settle()
        #expect(feed.eventsWorded == 5, "the session start that changed, alone")
        let after = try #require(ActivityTableFeedTests.timeline(feed))
        #expect(Self.events(after).map(\.id) == Self.events(before).map(\.id), "under its own identity")
        #expect(Self.events(after).contains { $0.what.spoken == "Started working in other-api" })
    }

    // MARK: Where they are, and are not

    /// Events are rows of the table: at 1× the timeline has its lines as before and the feed makes no row; the known
    /// issues of `ActivityDemoTests` for the 1× lines of these events stand.
    @Test func `at 1× the events are not lines, and nothing is made for them`() async throws {
        let feed = try Self.feed()
        let glance = try await Self.table(feed, depth: .glance)
        #expect(glance.rows.isEmpty && !glance.lines.isEmpty)
        #expect(feed.eventsWorded == 0)
        let plain = try await Self.table(Self.feed(reads: false, starts: false), depth: .glance)
        #expect(glance.lines == plain.lines, "the lines are the same with or without the events")
    }

    @Test func `a source that gives no starts and no reads gives no event rows`() async throws {
        let nothing = try await Self.table(Self.feed(reads: false, starts: false))
        #expect(Self.events(nothing).isEmpty)
        let startsOnly = try await Self.table(Self.feed(reads: false))
        #expect(Self.events(startsOnly).count == 3)
        let readsOnly = try await Self.table(Self.feed(starts: false))
        #expect(Self.events(readsOnly).count == 1)
    }

    /// Under All an event counts, and under the other chips it does not, so a chip never shows an event.
    @Test func `the chips count events under All only`() async throws {
        let withEvents = try await Self.table(Self.feed())
        let without = try await Self.table(Self.feed(reads: false, starts: false))
        #expect(withEvents.counts[.all] == (without.counts[.all] ?? 0) + 4)
        for filter in [ActivityFilter.new, .heldAndStopped] {
            #expect(withEvents.counts[filter] == without.counts[filter], "\(filter)")
            let kept = withEvents.tableEntries(filter, sort: .newestFirst).compactMap(\.row)
            #expect(kept.allSatisfy { $0.isConnection }, "\(filter)")
        }
    }

    // MARK: The copy guide's timeline at 4×

    /// Every row of the guide's timeline but the one that joins two services at 03:10 is a row at 4×, in the guide's
    /// order, with the guide's sentence in its strip: the connections', the session starts' and the read's. The 1×
    /// feed still lacks the last three (`ActivityDemoTests`' known issues); the table has them.
    @Test(arguments: ActivityDemoTests.Moment.allCases)
    func `the guide's timeline is among the rows, in the guide's order`(moment: ActivityDemoTests.Moment) async throws {
        let clock = ActivityFeedTests.Clock(moment.time)
        let table = try await Self.table(Self.feed(clock: clock))
        let rows = try Demo.guideRows(at: moment).filter { $0.time != "03:10" }
        let strips = table.rows.map { Demo.Row(Demo.formatter.clockTime($0.time), $0.detail.sentence.spoken) }
        let (found, missing) = Demo.places(of: rows, in: strips)
        #expect(missing == nil, "not found in its place: \(missing?.testDescription ?? "")")
        #expect(found.count == rows.count)
        // The 09:39 read and the starts are among them.
        let sentences = Set(strips.map(\.sentence))
        #expect(rows.allSatisfy { sentences.contains($0.sentence) })
    }

    // MARK: Another account's row

    @Test func `another account's row has its address and no site name, and says whose it is`() async throws {
        let table = try await Self.table(Self.feed())
        let other = try #require(table.rows.first { $0.who.spoken == "sync-helper" })
        #expect(other.isConnection && other.actor == .other)
        #expect(other.destination.spoken == "Another account on this Mac")
        #expect(other.destinationDetail?.spoken == "192.0.2.17")
        #expect(other.what.spoken.contains("Sight") == false)
        #expect(other.sent.text == "12 KB" && other.received.text == "48 KB")
        #expect(other.verdict == .allowed && other.verdictText == "Allowed")
        // The strip says it in a field of its own, with the address, the port and the sentence.
        #expect(other.detail.account?.spoken == "Another account on this Mac")
        #expect(other.detail.host?.spoken == "192.0.2.17" && other.detail.port == "443")
        #expect(other.detail.tool == nil)
        #expect(ActivityStripField.fields(other).map(\.kind)
            == [.who, .account, .host, .port, .firstSeen, .sent, .received, .verdict])
        // No site is named anywhere in the row: not in a cell, not in the strip.
        let cells: [ActivityCellText?] = [
            other.who, other.what, other.destination, other.destinationDetail, other.detail.who,
            other.detail.account, other.detail.host,
        ]
        for word in cells.compactMap({ $0?.spoken }) {
            #expect(!word.contains(".example") && !word.lowercased().contains("github"), "\(word)")
        }
        #expect(other.detail.sentence.spoken
            == "sync-helper sent 12 KB to an address Sight doesn't recognize (192.0.2.17) and received 48 KB.")
    }

    /// The row sorts and filters as any: under All, not under New or Held and stopped, and by its time between the
    /// guide's rows.
    @Test func `another account's row is in its place by time, under All only`() async throws {
        let table = try await Self.table(Self.feed())
        let other = try #require(table.rows.first { $0.who.spoken == "sync-helper" })
        let order = table.tableEntries(.all, sort: .newestFirst).compactMap(\.row)
        let place = try #require(order.firstIndex { $0.id == other.id })
        #expect(Demo.formatter.clockTime(other.time) == "09:48")
        #expect(order[place - 1].time > other.time && order[place + 1].time < other.time)
        for filter in [ActivityFilter.new, .heldAndStopped] {
            #expect(!table.tableEntries(filter, sort: .newestFirst).compactMap(\.row).contains { $0.id == other.id })
        }
    }
}
