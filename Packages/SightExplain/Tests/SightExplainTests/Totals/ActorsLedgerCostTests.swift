// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Measures what a day's sums by actor cost by how many connections the day had: kept from read to read, and made
/// whole at each read.
/// It is only meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=actors swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightExplain --filter ActorsLedgerCostTests
///
/// The figures are in `docs/engineering/views.md` §14.5. It bounds no time.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "actors"))
struct ActorsLedgerCostTests {
    /// The connections of a day that are open at its end.
    static let open = 200

    /// 18 apps and 4 agents' sessions, and 300 places that each reaches in turn.
    struct Cast {
        let apps: [Subject]
        let agents: [Subject]
        let places: [Destination]

        init() throws {
            apps = try (0 ..< 18).map { try Actors.app("app-\($0)") }
            agents = try (0 ..< 4).map { _ in try Actors.agent(ActorID(), session: SessionID()) }
            places = try (0 ..< 300).map { try Places.host("host-\($0).example") }
        }

        /// So many connections one after another between two moments, one in ten a session's, the last `open` of them
        /// still open at the end.
        func connections(
            _ count: Int, from first: Double, to last: Double, open: Int
        ) throws -> [BurstGrouper.Input] {
            try (0 ..< count).map { index in
                let subject = index.isMultiple(of: 10) ? agents[index / 10 % 4] : apps[index % 18]
                let start = first + Double(index) * (last - first) / Double(count)
                let record = Record(subject, places[index % 300]).with { ($0.firstSeen, $0.end) = (start, start + 1) }
                return try (index >= count - open ? record.open(at: last) : record).input
            } + [Marks.watermark(last)]
        }
    }

    @Test func `a read costs what the actors and the open connections do`() throws {
        print("| Connections | Held | Of them records | One minute more | Read | Made whole and read |")
        print("|---|---|---|---|---|---|")
        let clock = ContinuousClock()
        let cast = try Cast()
        for count in [1000, 10000, 30000, 100_000] {
            let inputs = try cast.connections(count, from: 0, to: 85000, open: Self.open)
            let minute = try cast.connections(60, from: 85000, to: 85060, open: 0)
            let before = DestinationLedgerCostTests.heapInUse()
            var ledger = ActorsLedger(dayStart: Clock.start)
            ledger.apply(inputs, treatedAsBrowsers: [])
            let heap = DestinationLedgerCostTests.heapInUse() - before
            // A page holds the last read while the next is made, so the first change copies what the two share.
            let last = ledger
            let more = clock.measure { ledger.apply(minute, treatedAsBrowsers: []) }
            var kept: [ActorToday] = []
            let read = clock.measure {
                kept = ActorsToday(ledger, connections: AgentsReading.knowsAll, at: Clock.at(85060)).actors
            }
            var whole: [ActorToday] = []
            let made = clock.measure {
                whole = ActorsToday(inputs + minute, dayStart: Clock.start, at: Clock.at(85060)).actors
            }
            withExtendedLifetime(last) {}
            #expect(kept == whole && kept.count == 22 && ledger.openConnections == Self.open)
            print(String(
                format: "| %d | %.1f MB | %d | %.1f ms | %.1f ms | %.0f ms |", count, Double(heap) / 1e6,
                ledger.heldRecords, more / .milliseconds(1), read / .milliseconds(1), made / .milliseconds(1)
            ))
        }
    }
}
