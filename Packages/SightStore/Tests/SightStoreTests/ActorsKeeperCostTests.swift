// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// Measures what the day of who runs costs over a real file (`AgentsReader`): what stays in memory of a stored day
/// while no page is in sight, and how long a page's first read takes, a minute's read, and one with nothing new.
/// It is only meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=keeper swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter ActorsKeeperCostTests
///
/// The figures are in `docs/engineering/views.md` §14.5. It bounds no time.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "keeper"))
struct ActorsKeeperCostTests {
    /// A day that a sampler looked at: 18 apps and 20 agents' sessions reach 300 addresses in turn, and one connection
    /// in ten is a session's. Of ten, seven are seen for ten seconds, two for five minutes, and one for two hours.
    private struct Day {
        static let end = 85000.0

        let fixture: FlowStoreFixture
        private let apps: [FlowAttribution]
        private let agents: [FlowAttribution]
        private let sessions: [FlowSession]

        init() async throws {
            fixture = try await FlowStoreFixture.make()
            apps = try (0 ..< 18).map { number in
                try Made.app("/Applications/Example \(number).app", process: Made.process(Int32(5000 + number)))
            }
            let roots = (0 ..< 20).map { Made.root(Int32(4000 + $0)) }
            agents = try roots.map { try Made.agent($0, process: Made.process($0.process.pid)) }
            sessions = try roots.map { try MadeSession(root: $0).session() }
        }

        /// Writes connections as the pipeline does: a batch for each fifteen seconds, and each again at its end.
        func write(_ numbers: Range<Int>, from first: Double, to last: Double) async throws {
            let count = Int((last - first) / 15)
            var changes = [[FlowChange]](repeating: [], count: count)
            for number in numbers {
                let place = Double(number - numbers.lowerBound) / Double(numbers.count)
                let start = first + place * (last - first)
                let end = start + [10, 10, 10, 10, 10, 10, 10, 300, 300, 7200][number % 10]
                let (opened, ended) = (Int((start - first) / 15), Int((end - first) / 15))
                try changes[min(opened, count - 1)].append(flow(number, from: start, to: nil).opened(fixture.looks))
                if ended < count {
                    try changes[ended].append(flow(number, from: start, to: end).updated())
                }
            }
            for (index, changes) in changes.enumerated() {
                let (looked, isFirst) = (Made.time(first + Double(index + 1) * 15), first == 0 && index == 0)
                try await fixture.store.write(FlowBatch(
                    runs: [FlowRunProgress(
                        run: fixture.looks, of: FlowStoreFixture.looksRun, readThrough: looked, latestLook: looked,
                        ended: nil
                    )],
                    sessions: isFirst ? sessions : [],
                    changes: changes
                ))
            }
            // Nothing is told past what the source that is furthest behind was read through, so with the fixture's
            // other run left where it began every connection would wait to be told.
            try await fixture.look(at: last)
        }

        private func flow(_ number: Int, from start: Double, to end: Double?) throws -> MadeFlow {
            let maker = number.isMultiple(of: 10) ? agents[number / 10 % 20] : apps[number % 18]
            var flow = try MadeFlow.seen(1, at: start, maker)
            let own = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
            flow.identifier = ConnectionID(rawValue: UUID(uuid: (
                0, 0, 0, 0, 0, 0, 0x40, 0, own[0] | 0x80, own[1], own[2], own[3], own[4], own[5], own[6], own[7]
            )))
            let place = number * 31 % 300
            let address = InternetAddress.ipv4(198, 51, UInt8(100 + place / 200), UInt8(1 + place % 200))
            flow.remote = .known(Endpoint(address: address, port: 443))
            if let end {
                (flow.lastSeen, flow.end) = try (end - 5, FlowEnd(
                    time: Made.time(end), isExact: false, isInsideGap: false
                ))
            }
            return flow
        }

        /// The telling of the day for one page, as Activity and Network each have one.
        func days() -> StoredDays {
            StoredDays(
                store: fixture.store, sources: [.sampling],
                names: DayNames(agents: [], browsers: BrowserList(bundlePaths: [], signatures: []))
            ) { _ in Made.time(0) }
        }

        func reader() -> AgentsReader {
            AgentsReader(
                source: days().source(browsers: BrowserSessions()) {
                    ObserverState(.observing, since: nil, processesNotRead: .known(0))
                },
                running: RunningSessions(nil, personUserID: 501)
            )
        }
    }

    private static func heapInUse() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    /// A read, and how many connections the day has by it.
    private static func read(_ reader: AgentsReader, at second: Double) async throws -> (took: Double, actors: Int) {
        var actors = 0
        let took = try await ContinuousClock().measure {
            let reading = try #require(await reader.reading(at: Made.time(second)))
            #expect(reading.closed == nil)
            actors = ListedDay(reading, at: Made.time(second)).today.actors.count
        }
        return (took / .milliseconds(1), actors)
    }

    @Test(arguments: [1000, 30000, 100_000])
    func `what a day of who runs keeps in memory and takes to read`(connections: Int) async throws {
        let day = try await Day()
        try await day.write(0 ..< connections, from: 0, to: Day.end)
        // What a first read leaves behind that is not the day's: the database's own pages, and tables made once.
        _ = try await Self.read(day.reader(), at: Day.end)
        let before = Self.heapInUse()
        let reader = day.reader()
        let first = try await Self.read(reader, at: Day.end)
        let held = Self.heapInUse() - before
        try await day.write(connections ..< connections + 60, from: Day.end, to: Day.end + 60)
        let minute = try await Self.read(reader, at: Day.end + 60)
        let nothing = try await Self.read(reader, at: Day.end + 60)
        await reader.dayBeganAgain()
        let left = Self.heapInUse() - before
        #expect(first.actors == 38, "with any left out, what is measured is not the whole day")
        #expect(minute.actors == 38)
        if connections == 1000 {
            print("| Connections | Held | After an erase | First read | A minute's read | Nothing new |")
            print("|---|---|---|---|---|---|")
        }
        print(String(
            format: "| %d | %.2f MB | %.2f MB | %.0f ms | %.1f ms | %.1f ms |", connections, Double(held) / 1e6,
            Double(left) / 1e6, first.took, minute.took, nothing.took
        ))
    }

    /// Tells one page the day until it has all of it, and gives how far that is.
    private static func tell(_ days: StoredDays, from start: LedgerPosition?, at second: Double) async throws
        -> LedgerPosition
    {
        var position = start
        while true {
            let told = try await days.tell(from: position, at: Made.time(second)).inputs
            position = told.position
            guard told.hasMore else { return told.position }
        }
    }

    /// What the telling itself keeps, without anything a page makes of it: after the day, and after a minute more.
    @Test(arguments: [1000, 30000, 100_000])
    func `what the telling of a day keeps for each page that has one`(connections: Int) async throws {
        let day = try await Day()
        try await day.write(0 ..< connections, from: 0, to: Day.end)
        _ = try await Self.tell(day.days(), from: nil, at: Day.end)
        let before = Self.heapInUse()
        let days = day.days()
        let position = try await Self.tell(days, from: nil, at: Day.end)
        let held = Self.heapInUse() - before
        try await day.write(connections ..< connections + 60, from: Day.end, to: Day.end + 60)
        _ = try await Self.tell(days, from: position, at: Day.end + 60)
        let later = Self.heapInUse() - before
        if connections == 1000 {
            print("| Connections | One page's telling | A minute later |")
            print("|---|---|---|")
        }
        print(String(
            format: "| %d | %.2f MB | %.2f MB |", connections, Double(held) / 1e6, Double(later) / 1e6
        ))
        withExtendedLifetime(days) {}
    }
}
