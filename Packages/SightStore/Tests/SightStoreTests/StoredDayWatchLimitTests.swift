// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a page is told of the time in which the provider was at one of its two limits, its watch on short-lived
/// programs or the most sockets one look reads, from what the provider says of itself to the words of the page, through
/// the pipeline's core and a real file (store.md §15.9).
@Suite(.timeLimit(.minutes(25)))
struct StoredDayWatchLimitTests {
    static let limits = [GapReason.watchLimited, .lookLimited]

    /// One o'clock, when Sight starts here.
    private static let started = 3600.0
    private static let app = PipelineProgram.app(10)

    private static func span(_ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap? {
        ObservationGap(from: StoreBench.streamTime(from), to: StoreBench.streamTime(to), reason: reason)
    }

    /// What the provider says while the span reaches from one moment to another, on its own clock.
    private static func limited(_ from: Double, _ to: Double, _ reason: GapReason) -> FlowSourceStatus {
        FlowSourceStatus(
            state: .looking,
            processesOverLimit: .known(0),
            watchLimited: reason == .watchLimited ? span(from, to, reason) : nil,
            lookLimited: reason == .lookLimited ? span(from, to, reason) : nil
        )
    }

    private static func page(of store: FlowStore) -> ToldPage {
        let names = DayNames(agents: [], browsers: PipelineProgram.browsers)
        return ToldPage(StoredDays(store: store, sources: [.sampling], names: names) { _ in Made.time(0) })
    }

    /// The page's lines on what may have been missed for want of keeping up.
    private static func lines(_ page: ToldPage, at now: Double) throws -> [String] {
        let time = Observed.known(Made.time(now))
        let words = PageWords(
            dayStart: Made.time(0),
            mark: Watermark(connections: time, processes: time, now: Made.time(now)),
            source: .sampling
        )
        return try words.network(page.inputs).sentences.compactMap(\.self).filter { $0.contains("may have missed") }
    }

    /// The spans of one limit that the store holds, from when to when in seconds.
    private static func rows(_ reason: GapReason, in flows: FlowsDatabase) async throws -> [[String]] {
        try await FlowStoreFixture.rows(
            """
            SELECT CAST(round(start - \(FlowRows.start)) AS INTEGER), CAST(round(finish - \(FlowRows.start)) AS INTEGER)
            FROM flow_gap WHERE stream = 1 AND reason = \(reason.code) ORDER BY start
            """,
            in: flows.database
        )
    }

    /// Lives some seconds, with a look and a commit at their end.
    private static func live(_ bench: inout StoreBench, _ seconds: Double) async {
        await bench.pass(seconds)
        await bench.endLook()
        await bench.commit()
    }

    @Test(arguments: limits)
    func `it is one row and one line as it grows, and the same line after a restart`(reason: GapReason) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        // Held to the end: the file is closed with it.
        defer { withExtendedLifetime(flows) {} }
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(store, [Self.app], at: Self.started)
        await bench.subscribe([PipelineFlow(1, Self.app, at: Self.started)])
        var page = Self.page(of: store)
        // Ten minutes after the start it is at its limit, for ten minutes, while the connection stays open.
        for end in [4260.0, 4500, 4800] {
            bench.status = Self.limited(4200, end, reason)
            await Self.live(&bench, end + 20 - bench.now)
            try await page.read(at: Made.time(bench.now))
            #expect(try await Self.rows(reason, in: flows) == [["4200", "\(Int(end))"]])
        }
        #expect(page.books == 1, "the day is not told again")
        #expect(page.connections.last?.end == nil && page.connections.last?.lastSeen == Made.time(bench.now))
        let line = "Sight may have missed connections from 01:10 to 01:20."
        #expect(try Self.lines(page, at: bench.now) == [line])
        _ = await bench.quit()

        bench = StoreBench(store, [Self.app], at: 7200)
        await bench.subscribe()
        await Self.live(&bench, 60)
        page = Self.page(of: store)
        try await page.read(at: Made.time(bench.now))
        #expect(try Self.lines(page, at: bench.now) == [line])
        #expect(try await Self.rows(reason, in: flows) == [["4200", "4800"]])
    }

    /// The store keeps which limit it was, for a session's page that shows when programs went unread.
    @Test func `where both limits meet, it is two rows and one line`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        defer { withExtendedLifetime(flows) {} }
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(store, [], at: Self.started)
        await bench.subscribe()
        bench.status = FlowSourceStatus(
            state: .looking, processesOverLimit: .known(0),
            watchLimited: Self.span(4200, 4500, .watchLimited), lookLimited: Self.span(4440, 4800, .lookLimited)
        )
        await Self.live(&bench, 1300)
        #expect(try await Self.rows(.watchLimited, in: flows) == [["4200", "4500"]])
        #expect(try await Self.rows(.lookLimited, in: flows) == [["4440", "4800"]])
        var page = Self.page(of: store)
        try await page.read(at: Made.time(bench.now))
        #expect(try Self.lines(page, at: bench.now) == ["Sight may have missed connections from 01:10 to 01:20."])
    }

    @Test(arguments: limits)
    func `an erase in the middle leaves the time since`(reason: GapReason) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        defer { withExtendedLifetime(flows) {} }
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(store, [], at: Self.started)
        await bench.subscribe()
        bench.status = Self.limited(4200, 4260, reason)
        await Self.live(&bench, 900)
        #expect(try await Self.rows(reason, in: flows) == [["4200", "4260"]])
        let erased = bench.now
        _ = try await store.eraseActivity(at: Made.time(erased))
        bench.core.erase(at: bench.moment)
        await bench.subscribe()
        await Self.live(&bench, 20)
        #expect(try await Self.rows(reason, in: flows).isEmpty, "it was over before the erase")
        bench.status = Self.limited(4200, 4800, reason)
        await Self.live(&bench, 300)
        #expect(erased == 4500)
        #expect(try await Self.rows(reason, in: flows) == [["4500", "4800"]])
    }
}
