// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Testing

/// Measures what one request for capabilities costs each source on this Mac. The sampler asks a source again every
/// minute while it is unavailable or its reads fail (docs/engineering/architecture.md §6.2), so a Mac without a
/// battery pays one such request a minute for as long as the app runs. It reads this Mac, so it runs only when asked
/// for:
///
///     SIGHT_MEASURE=asks swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter CapabilityAskCostTests
///
/// The results are printed; the figures in docs/engineering/architecture.md §6.5 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "asks"))
struct CapabilityAskCostTests {
    static let asks = 500

    @Test func `one request for capabilities costs each source well under a millisecond of CPU`() async throws {
        let sources: [any MetricSource] = [
            CPUSource(),
            MemorySource(),
            DiskSpaceSource(),
            DiskIOSource(),
            NetworkSource(),
            BatterySource(),
            PowerSource(),
        ]
        print("Cost of capabilities(): the first request, then \(Self.asks) in a row, this process only")
        print("| Source | First request, CPU | CPU per request | Wall time per request | Share of one core at one a"
            + " minute |")
        print("|---|---|---|---|---|")
        for source in sources {
            let first = try await Self.measure(source, asks: 1)
            let later = try await Self.measure(source, asks: Self.asks)
            print(String(
                format: "| `%@` | %.3f ms | %.3f ms | %.3f ms | %.6f%% |",
                source.id.text,
                first.cpu * 1000,
                later.cpu * 1000,
                later.wall * 1000,
                later.cpu / 60 * 100
            ))
            // The figure the rate of one request a minute was agreed on: about a millisecond at most.
            #expect(later.cpu < 0.001)
        }
    }

    /// The CPU time of this process and the wall time, per request, over `asks` requests in a row.
    static func measure(_ source: any MetricSource, asks: Int) async throws -> (cpu: Double, wall: Double) {
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< asks {
            _ = await source.capabilities()
        }
        let after = try CostRun.Usage.now()
        return (
            cpu: (after.cpuSeconds - before.cpuSeconds) / Double(asks),
            wall: start.duration(to: .now) / .seconds(1) / Double(asks)
        )
    }
}
