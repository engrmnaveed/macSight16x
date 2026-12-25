// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Synchronization
import Testing

/// The feed's 4× page (B4; views.md §13.10): one row for each burst that has a 1× line, each made from the burst's
/// `ConnectionRow` and the connection templates once, off the main actor, and again only when the burst's value
/// changes; the chips and the gaps as at 1×.
@Suite(.hangCeiling)
@MainActor
struct ActivityTableFeedTests {
    typealias Base = ActivityFeedTests

    static func timeline(_ feed: ActivityFeed) -> ActivityTimeline? {
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline")
            return nil
        }
        return timeline
    }

    /// The feed read at a depth at a moment.
    static func read(_ feed: ActivityFeed, depth: Depth) async -> ActivityTimeline? {
        feed.setDepth(depth)
        feed.setShown(true)
        await feed.settle()
        return timeline(feed)
    }

    /// The day's bursts at a moment, grouped at once.
    static func bursts(at moment: Date) throws -> [Burst] {
        try BurstGrouper.group(Base.activity().inputs(through: moment))
    }

    @Test func `a row for each burst that has a line at 1×, and the chips count the same`() async throws {
        let feed = try Base.feed()
        let table = try #require(await Self.read(feed, depth: .detail))
        #expect(table.lines.isEmpty && table.depth == .detail)
        let glance = try #require(await Self.read(feed, depth: .glance))
        let covered = try ConnectionTimeline.lines(
            of: Self.bursts(at: Base.scenario.now),
            at: DemoActivity.watermark(at: Base.scenario.now),
            depth: .glance,
            context: Base.context,
            verb: .talking
        ).flatMap(\.bursts).map(\.serial)
        #expect(Set(table.rows.map(\.id.rawValue)) == Set(covered))
        #expect(table.rows.count == covered.count, "one row for each burst")
        #expect(table.rows.count > glance.lines.count, "the 1× day has a joined line")
        for filter in [ActivityFilter.new, .heldAndStopped] {
            #expect(table.counts[filter] == glance.counts[filter], "\(filter)")
            #expect((table.counts[filter] ?? 0) > 0, "\(filter)")
        }
        #expect(table.gaps == glance.gaps && !table.gaps.isEmpty, "the gap is drawn at 4× too")
        let order = table.rows.map { ($0.time, $0.id) }
        #expect(zip(order, order.dropFirst()).allSatisfy { $0 > $1 }, "newest first")
    }

    /// Each cell is exactly what `SightExplain` made for the burst: the Actor column is `connectionActor`'s reading,
    /// What happened the line's sentence at 4×, and the rest the `ConnectionRow`'s (check 2 of M2-11's plan).
    @Test func `each cell is the burst's own words`() async throws {
        let feed = try Base.feed()
        let table = try #require(await Self.read(feed, depth: .detail))
        let moment = Base.scenario.now
        let bursts = try Self.bursts(at: moment)
        let lines = ConnectionTimeline.lines(
            of: bursts, at: DemoActivity.watermark(at: moment), depth: .detail, context: Base.context, verb: .talking
        )
        let rows = Dictionary(uniqueKeysWithValues: table.rows.map { ($0.id.rawValue, $0) })
        #expect(lines.count == table.rows.count)
        for line in lines {
            let burst = try #require(bursts.first { [$0.id] == line.bursts })
            let row = try #require(rows[burst.id.serial])
            let cells = try #require(ConnectionRow(burst, session: nil, context: Base.context))
            Self.expectCell(row.who, Sentence.connectionActor(burst, context: Base.context))
            Self.expectCell(row.what, line.sentence)
            Self.expectCell(row.destination, cells.destination.title)
            #expect((row.destinationDetail == nil) == (cells.destination.detail == nil))
            if let detail = cells.destination.detail {
                Self.expectCell(row.destinationDetail, detail)
            }
            for (amount, cell) in [(row.sent, cells.sent), (row.received, cells.received)] {
                #expect(amount.text == cell.text && amount.bytes == cell.bytes)
                #expect(String(describing: amount.kind) == String(describing: cell.kind))
            }
            #expect(row.verdictText == cells.verdict.text)
            #expect(String(describing: row.verdict) == String(describing: cells.verdict))
            #expect(row.time == line.time)
            #expect(row.notice == line.notice.map(ActivityLine.Notice.init))
            #expect(row.actor == ActivityLine.Actor(burst.subject.shownKind))
        }
    }

    /// A cell's drawn text is the styled reading and its name runs are the reading's names; VoiceOver gets the plain
    /// reading.
    static func expectCell(
        _ cell: ActivityCellText?,
        _ sentence: Sentence,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let styled = sentence.reading(.styled)
        #expect(cell.map { String($0.text.characters) } == styled.text, sourceLocation: sourceLocation)
        #expect(cell?.spoken == sentence.reading(.plain).text, sourceLocation: sourceLocation)
        #expect(
            cell.map(nameRuns) == styled.names.map { String(styled.text[$0.range]) },
            sourceLocation: sourceLocation
        )
    }

    /// The text of each run a cell marks as a name, in order.
    static func nameRuns(_ cell: ActivityCellText) -> [String] {
        cell.text.runs.compactMap { run in
            run[ActivityNameRun.self] == nil ? nil : String(cell.text[run.range].characters)
        }
    }

    /// A row is made once; read again it is not made again; it is made again when its burst's value changes under the
    /// same identifier, and, for a row that reads against the time, when the watermark moves; nothing else is.
    @Test func `a row is made once, and again only when its burst changes`() async throws {
        let moment = Base.scenario.now
        let changes = try Base.activity().inputs(through: moment).filter {
            if case .watermark = $0 {
                false
            } else {
                true
            }
        }
        let open = try #require(changes.last { input in
            if case let .connection(record) = input {
                return record.end == nil
            }
            return false
        })
        guard case let .connection(record) = open else { return }
        let changed = try Self.remade(record, lastSeen: record.lastSeen.addingTimeInterval(1))
        let clock = Base.Clock(moment)
        let flag = Flag()
        let feed = ActivityFeed(
            source: ActivitySource { now in
                changes + (flag.isSet ? [.connection(changed)] : []) + [.watermark(DemoActivity.watermark(at: now))]
            },
            context: Base.context,
            now: { clock.now }
        )
        let first = try #require(await Self.read(feed, depth: .detail))
        let bursts = try Self.bursts(at: moment).count
        #expect(feed.burstsWorded == bursts)
        feed.refresh()
        await feed.settle()
        #expect(feed.burstsWorded == bursts, "read again, nothing is made again")
        flag.set()
        feed.refresh()
        await feed.settle()
        #expect(feed.burstsWorded == bursts + 1, "the changed burst alone, under its own identifier")
        let second = try #require(Self.timeline(feed))
        #expect(Set(second.rows.map(\.id)) == Set(first.rows.map(\.id)))
        let timed = try Self.bursts(at: moment).filter(ActivityWording.readsAgainstTime).count
        #expect(timed > 0)
        clock.set(moment.addingTimeInterval(5))
        feed.refresh()
        await feed.settle()
        #expect(feed.burstsWorded == bursts + 1 + timed, "the watermark moved: the rows that read against the time")
    }

    /// A record of a connection made again with another subject, tool or last sighting.
    static func remade(
        _ record: ConnectionActivity,
        subject: Subject? = nil,
        tool: ConnectionActivity.Tool? = nil,
        lastSeen: Date? = nil
    ) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: record.id, subject: subject ?? record.subject, tool: tool ?? record.tool,
            destination: record.destination, remote: record.remote, direction: record.direction, bytes: record.bytes,
            firstSeen: record.firstSeen, firstSeenIsStart: record.firstSeenIsStart,
            lastSeen: lastSeen ?? record.lastSeen,
            end: record.end, firstContact: record.firstContact, verdict: record.verdict, reason: record.reason,
            hold: record.hold, coverage: record.coverage, interval: record.interval
        )
    }

    @Test func `rows are made off the main actor, and the view takes them as they are`() async throws {
        let feed = try Base.feed()
        let table = try #require(await Self.read(feed, depth: .detail))
        #expect(!table.rows.isEmpty)
        // A row is made where it is worded: its initializer is isolated to no actor.
        let made = await Task.detached {
            ActivityTableRow(
                id: .init(1), actor: .other, time: .now, notice: nil,
                who: ActivityCellText(text: "Zed", names: [0 ..< 3], spoken: "Zed"),
                what: ActivityCellText(text: "Talked to GitHub", names: [], spoken: "Talked to GitHub"),
                destination: ActivityCellText(text: "GitHub", names: [0 ..< 6], spoken: "GitHub"),
                destinationDetail: nil,
                sent: .init(kind: .notKnown, text: "Not known", bytes: nil),
                received: .init(kind: .notKnown, text: "Not known", bytes: nil),
                verdict: .inScope, verdictText: "In scope",
                detail: ActivityDetail(
                    sentence: ActivityLine(
                        id: .init(1), actor: .other, text: "Zed talked to GitHub.", names: [0 ..< 3, 14 ..< 20],
                        spoken: "Zed talked to GitHub.", time: .now
                    ),
                    who: ActivityCellText(text: "Zed", names: [0 ..< 3], spoken: "Zed"),
                    tool: nil, host: nil, firstSeen: "Not known"
                )
            )
        }.value
        #expect(made.id == .init(1))
        #expect(!String(describing: made).contains("Zed") && !String(describing: made.who).contains("Zed"))
        #expect(!String(describing: made.detail).contains("Zed") && !String(reflecting: made.detail).contains("Zed"))
    }

    /// The chips filter at 4× by a row's notice, as at 1× (ruling D11).
    @Test func `the chips keep at 4× the rows of their notices`() async throws {
        let feed = try Base.feed()
        let table = try #require(await Self.read(feed, depth: .detail))
        let new = table.tableEntries(.new, sort: .newestFirst).compactMap(\.row)
        let held = table.tableEntries(.heldAndStopped, sort: .newestFirst).compactMap(\.row)
        #expect(!new.isEmpty && new.allSatisfy { $0.notice == .new })
        #expect(!held.isEmpty && held.allSatisfy { $0.notice == .held || $0.notice == .stopped })
        #expect(table.tableEntries(.all, sort: .newestFirst).compactMap(\.row).count == table.rows.count)
        for filter in ActivityFilter.allCases {
            #expect(table.tableEntries(filter, sort: .newestFirst).filter(\.isGap).count == table.gaps.count)
        }
    }
}

/// A flag a test's source reads, set from the test between reads.
final class Flag: Sendable {
    private let state = Mutex(false)

    var isSet: Bool {
        state.withLock { $0 }
    }

    func set() {
        state.withLock { $0 = true }
    }
}
