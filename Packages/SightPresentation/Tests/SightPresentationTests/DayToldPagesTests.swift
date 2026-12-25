// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
import SightUI
import Testing

/// What Activity and Network say of a day that its source has not told whole (views.md §13.8, §15.5): one without its
/// past connections, one of which some could not be read, one of the person's own processes alone, and one that nothing
/// was watching. The two read one source and never say more than one another.
@Suite(.hangCeiling)
@MainActor
struct DayToldPagesTests {
    static let unreadable = "Some of what Sight stored today couldn't be read, so there may have been more "
        + "connections than it shows."

    /// Both pages of a source, as they are after so many reads.
    static func pages(of source: DaySource, reads: Int = 1) async throws -> (ActivityPage, NetworkPage) {
        let wording = ActivityWording(source: source, context: ActivityDemoTests.context)
        let keeper = LedgerKeeper(source: source, context: ActivityDemoTests.context)
        for _ in 1 ..< reads {
            _ = await wording.read(at: NetworkDay.now, depth: .glance)
            _ = await keeper.read(at: NetworkDay.now)
        }
        return try await (
            #require(wording.read(at: NetworkDay.now, depth: .glance)).page,
            #require(keeper.read(at: NetworkDay.now)).page
        )
    }

    /// A telling of the book from its start or from where it was told, read up to 10:02.
    nonisolated static func telling(
        of book: LedgerBook = NetworkDay.book(), after position: LedgerPosition?, mark: UInt64,
        _ inputs: [BurstGrouper.Input], coverage: DayCoverage = .names(.exact), unreadable: Int = 0
    ) -> DayTelling {
        let now = NetworkDay.midnight.addingTimeInterval(36120)
        let read = Watermark(connections: .known(now), processes: .known(now), now: now)
        return DayTelling(
            inputs: LedgerInputs(
                of: book, after: position, mark: mark, inputs: inputs + [.watermark(read)], coverage
            ),
            begun: [],
            coverage: coverage,
            unreadable: unreadable
        )
    }

    // MARK: - Without its past connections

    /// Why the past is closed, and what each page says of it: Network in a heading and a line, Activity in one.
    struct Closed: Sendable {
        let why: PastClosed
        let title: String
        let detail: String
    }

    nonisolated static let closed = [
        Closed(
            why: .clearing, title: "Today's connections can't be shown yet.",
            detail: "Sight is clearing stored data first."
        ),
        Closed(
            why: .noRoom(needed: 1_200_000_000), title: "Today's connections can't be shown yet.",
            detail: "Sight couldn't clear stored data: it needs about 1.2 GB of free space. "
                + "It tries again within the hour."
        ),
        Closed(
            why: .noRoom(needed: nil), title: "Today's connections can't be shown yet.",
            detail: "Sight couldn't clear stored data: the disk has too little free space. "
                + "It tries again within the hour."
        ),
        Closed(
            why: .clearingFailed, title: "Today's connections can't be shown yet.",
            detail: "Sight couldn't clear stored data. It tries again within the hour."
        ),
        Closed(
            why: .notReadable, title: "Sight couldn't read today's connections.",
            detail: "It tries again every minute."
        ),
        Closed(
            why: .notOpened, title: "Sight couldn't open its stored data.",
            detail: "It tries again the next time it starts. Until then, no connections are recorded."
        ),
    ]

    @Test(arguments: closed)
    func `a day without its past connections says why on both pages`(row: Closed) async throws {
        let source = DaySource.telling { position, moment in
            DayTelling(
                nothingReadOf: NetworkDay.book(), after: position, at: moment, because: row.why, .names(.exact)
            )
        }
        let (activity, network) = try await Self.pages(of: source)
        #expect(activity == .unavailable("\(row.title) \(row.detail)"))
        #expect(network == .unavailable(NetworkUnavailable(title: row.title, detail: row.detail)))
    }

    /// One read of the store failed: what was told of the day before then stays off the pages, though they still hold
    /// it. Told the rest, they go on from there.
    @Test func `a day that could not be read goes, and comes back with what was told before`() async throws {
        let inputs = try [NetworkDay.connection(after: 60), NetworkDay.connection(after: 7200, to: .npm)]
        let calls = Counter()
        func source() -> DaySource {
            .telling { position, moment in
                calls.add()
                return switch position?.mark {
                case nil:
                    Self.telling(after: nil, mark: 1, [inputs[0]])
                case 1 where calls.value % 3 == 2:
                    DayTelling(
                        nothingReadOf: NetworkDay.book(), after: position, at: moment, because: .notReadable,
                        .names(.exact)
                    )
                default:
                    Self.telling(after: position, mark: 2, [inputs[1]])
                }
            }
        }
        let wording = ActivityWording(source: source(), context: ActivityDemoTests.context)
        var pages: [ActivityPage] = []
        for _ in 0 ..< 3 {
            try await pages.append(#require(wording.read(at: NetworkDay.now, depth: .glance)).page)
        }
        guard case let .timeline(before) = pages[0], case let .timeline(after) = pages[2] else {
            Issue.record("no timeline")
            return
        }
        #expect(pages[1] == ActivityPage(.notRead))
        #expect(after.lines.map(\.id).suffix(1) == before.lines.map(\.id)[...] && after.lines.count == 2)
        let keeper = LedgerKeeper(source: source(), context: ActivityDemoTests.context)
        var lists: [NetworkPage] = []
        for _ in 0 ..< 3 {
            try await lists.append(#require(keeper.read(at: NetworkDay.now)).page)
        }
        #expect(try NetworkDay.rows(lists[0]).count == 1)
        #expect(lists[1] == .unavailable(NetworkUnavailable(.notRead)))
        #expect(try NetworkDay.rows(lists[2]).count == 2)
    }

    /// The store clears where a browser connected. The day is then another book without its connections, and one more
    /// with them (store.md §15.12). Meanwhile the pages hold none of them, so no line of the day after is taken for one
    /// of before, while a place that is on the list again is the same row.
    @Test func `a day whose past was closed comes back with new lines, and with the rows it had`() async throws {
        let input = try NetworkDay.connection(after: 60)
        func source() -> DaySource {
            .telling { position, moment in
                switch position?.book.edition {
                case nil:
                    Self.telling(after: nil, mark: 1, [input])
                case 1:
                    DayTelling(
                        nothingReadOf: NetworkDay.book(edition: 2), at: moment, because: .clearing, .names(.exact)
                    )
                default:
                    Self.telling(of: NetworkDay.book(edition: 3), after: nil, mark: 1, [input])
                }
            }
        }
        let wording = ActivityWording(source: source(), context: ActivityDemoTests.context)
        let keeper = LedgerKeeper(source: source(), context: ActivityDemoTests.context)
        func read() async throws -> (ActivityPage, NetworkPage) {
            try await (
                #require(wording.read(at: NetworkDay.now, depth: .glance)).page,
                #require(keeper.read(at: NetworkDay.now)).page
            )
        }
        let (before, closed) = try await (read(), read())
        #expect(await wording.whole.bursts.isEmpty)
        #expect(closed == (ActivityPage(.clearing), .unavailable(NetworkUnavailable(.clearing))))
        let after = try await read()
        guard case let .timeline(old) = before.0, case let .timeline(new) = after.0 else {
            Issue.record("no timeline")
            return
        }
        #expect(old.lines.count == 1 && old.lines.map(\.spoken) == new.lines.map(\.spoken))
        #expect(Set(old.lines.map(\.id)).isDisjoint(with: new.lines.map(\.id)))
        let rows = try (NetworkDay.rows(before.1), NetworkDay.rows(after.1))
        #expect(rows.0.count == 1 && rows.0.map(\.id) == rows.1.map(\.id))
    }

    // MARK: - Some of it could not be read

    @Test func `a day of which some could not be read is not told as a whole one`() async throws {
        let input = try NetworkDay.connection(after: 60)
        for count in [0, 1] {
            let source = DaySource.telling { position, _ in
                Self.telling(after: position, mark: 1, position == nil ? [input] : [], unreadable: count)
            }
            let (activity, network) = try await Self.pages(of: source)
            guard case let .timeline(timeline) = activity else { throw ActivityFixtureFailure.otherPage }
            let notes = count == 0 ? [] : [Self.unreadable]
            #expect(timeline.mayHaveMissed == (count > 0) && timeline.notes == notes)
            #expect(timeline.nothing == (count == 0 ? nil : NetworkReadThroughTests.nothingSeen))
            #expect(try NetworkDay.list(network).notes == notes)
            #expect(try NetworkDay.amount("GitHub", in: network) == (count == 0 ? "1.0 KB" : "At least 1.0 KB"))
        }
    }

    /// Connections are missing from the lines of every depth, and not from those of 1× alone.
    @Test(arguments: Depth.allCases)
    func `that some could not be read is said at every depth, with lines and without`(depth: Depth) async throws {
        for inputs in try [[], [NetworkDay.connection(after: 60)]] {
            let source = DaySource.telling { position, _ in
                Self.telling(after: position, mark: 1, position == nil ? inputs : [], unreadable: 1)
            }
            let wording = ActivityWording(source: source, context: ActivityDemoTests.context)
            let page = try #require(await wording.read(at: NetworkDay.now, depth: depth)).page
            guard case let .timeline(timeline) = page else { throw ActivityFixtureFailure.otherPage }
            #expect(timeline.isEmpty == inputs.isEmpty && timeline.notes == [Self.unreadable])
        }
    }

    /// The count is the book's so far: a later answer that has nothing new to say of it does not take it back, and
    /// another book has its own.
    @Test func `it is said for as long as the source says so, and not of another book`() async throws {
        let calls = Counter()
        let source = DaySource.telling { position, _ in
            calls.add()
            let isFirstBook = calls.value < 3
            return Self.telling(
                after: isFirstBook ? position : nil, mark: 1, [], unreadable: isFirstBook ? 1 : 0
            )
        }
        let wording = ActivityWording(source: source, context: ActivityDemoTests.context)
        var notes: [[String]] = []
        for _ in 0 ..< 3 {
            let page = try #require(await wording.read(at: NetworkDay.now, depth: .glance)).page
            guard case let .timeline(timeline) = page else { throw ActivityFixtureFailure.otherPage }
            notes.append(timeline.notes)
        }
        #expect(notes == [[Self.unreadable], [Self.unreadable], []])
    }

    // MARK: - Whose processes, and none at all

    /// Live mode's sampler sees the person's own processes, and looks: both pages say so of a day with nothing in it.
    @Test func `a day the sampler alone tells says whose it is, and that it looks`() async throws {
        let coverage = DayCoverage([.sampling])
        let source = DaySource.telling(coverage: coverage) { position, _ in
            Self.telling(after: position, mark: 1, [], coverage: coverage)
        }
        let (activity, network) = try await Self.pages(of: source)
        guard case let .timeline(timeline) = activity else { throw ActivityFixtureFailure.otherPage }
        let empty = try NetworkDay.empty(network)
        #expect(timeline.covers == .yourProcesses && empty.covers == .yourProcesses)
        #expect(timeline.mayHaveMissed && timeline.nothing == empty.title)
        #expect(timeline.notes == empty.notes && !empty.notes.isEmpty)
    }

    /// The same of the day of looks that demo mode's sampler has, in each of the states that are not the words of its
    /// lines: every note that is not of a gap, which is a line of the timeline, nor of what a list alone leaves out.
    @Test func `a day of looks says at 1× what the list by program says of it`() async throws {
        let activity = try ActivityDemoTests.activity(seenBy: .sampler)
        let source = DemoDayTelling(scenario: ActivityDemoTests.scenario, activity: activity).source
        let (page, network) = try await Self.pages(of: source)
        guard case let .timeline(timeline) = page else { throw ActivityFixtureFailure.otherPage }
        let list = try NetworkDay.list(network)
        #expect(timeline.notes == [ActivitySampledDayTests.looks, ActivitySampledDayTests.noNames])
        #expect(list.notes.filter(timeline.notes.contains) == timeline.notes)
        #expect(timeline.covers == list.covers && timeline.mayHaveMissed)
    }

    /// With no provider nothing is watching: an empty day would say that nothing went online. Where a source looked
    /// earlier in the day and does not now, what it saw stays.
    @Test func `a day that nothing watches is Unavailable, unless something was seen in it`() async throws {
        let nothing = DaySource.telling(coverage: DayCoverage([])) { position, _ in
            Self.telling(after: position, mark: 1, [], coverage: DayCoverage([]))
        }
        let (activity, network) = try await Self.pages(of: nothing)
        #expect(activity == .unavailable("Connections aren't visible yet."))
        #expect(network == .unavailable(NetworkUnavailable(.notVisibleYet)))
        let input = try NetworkDay.connection(after: 60)
        let once = DaySource.telling(coverage: DayCoverage([])) { position, _ in
            Self.telling(after: position, mark: 1, position == nil ? [input] : [], coverage: DayCoverage([]))
        }
        let seen = try await Self.pages(of: once, reads: 2)
        guard case let .timeline(timeline) = seen.0 else { throw ActivityFixtureFailure.otherPage }
        #expect(try timeline.lines.count == 1 && timeline.mayHaveMissed && NetworkDay.rows(seen.1).count == 1)
    }
}
