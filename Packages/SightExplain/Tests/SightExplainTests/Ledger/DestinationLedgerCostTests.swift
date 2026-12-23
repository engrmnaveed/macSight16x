// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Measures what a day's ledger costs by how many places it reached, up to the most it lists and past it, and what more
/// connections to the same places add.
/// It is only meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=ledger swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightExplain --filter DestinationLedgerCostTests
///
/// It prints the heap the ledger holds, the time to apply the day's inputs in one call, the time to apply one more, and
/// the time to read the day. The figures are in `docs/engineering/views.md` §15.1. It bounds no time.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "ledger"))
struct DestinationLedgerCostTests {
    struct Measure {
        var heap = 0
        var apply = Duration.zero
        var one = Duration.zero
        var day = Duration.zero
        var entries = 0
    }

    static func heapInUse() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    /// A day of `connections` connections, from 20 apps to `places` hosts in turn.
    static func measure(places: Int, connections: Int, isOpen: Bool = false) throws -> Measure {
        let apps = try (0 ..< 20).map { try Actors.app("app-\($0)") }
        let hosts = try (0 ..< places).map { try Places.host("host-\($0).example") }
        let inputs = try (0 ..< connections).map { index in
            let ended = Record(apps[index / places % apps.count], hosts[index % places])
            return try (isOpen ? ended.open(at: 12) : ended).input
        }
        let next = try Record(apps[0], hosts[0]).input
        var measure = Measure()
        let clock = ContinuousClock()
        let before = heapInUse()
        var ledger = DestinationLedger(start: Clock.start)
        measure.apply = clock.measure { ledger.apply(inputs) }
        measure.heap = heapInUse() - before
        measure.day = clock.measure { measure.entries = ledger.day.entries.count }
        measure.one = clock.measure { ledger.apply([next]) }
        withExtendedLifetime(inputs) {}
        return measure
    }

    static func milliseconds(_ duration: Duration) -> Double {
        duration / .milliseconds(1)
    }

    @Test func `a ledger grows with the places a day reached and not with its connections`() throws {
        print("| Places | Connections | Heap | A place | Apply all | Apply one more | Read the day |")
        print("|---|---|---|---|---|---|---|")
        var heaps: [Int: Int] = [:]
        for (places, connections, isOpen) in [
            (100, 100, false), (100, 10000, false), (100, 100_000, false), (100, 10000, true),
            (1000, 1000, false), (2000, 10000, false), (10000, 10000, false), (16384, 16384, false),
            (16384, 160_000, false), (50000, 50000, false), (200_000, 200_000, false),
        ] {
            let measure = try Self.measure(places: places, connections: connections, isOpen: isOpen)
            #expect(measure.entries == min(places, DestinationLedger.Limits.standard.places))
            print(String(
                format: "| %d | %d%@ | %.2f MB | %d B | %.1f ms | %.3f ms | %.1f ms |",
                places, connections, isOpen ? " open" : "", Double(measure.heap) / 1e6, measure.heap / places,
                Self.milliseconds(measure.apply), Self.milliseconds(measure.one), Self.milliseconds(measure.day)
            ))
            if !isOpen, places == 100 {
                heaps[connections] = measure.heap
            }
        }
        // Every app has reached every place by 10,000 connections, and ten times as many add nothing.
        let full = try #require(heaps[10000])
        let later = try #require(heaps[100_000])
        #expect(later < full + full / 10)
    }
}
