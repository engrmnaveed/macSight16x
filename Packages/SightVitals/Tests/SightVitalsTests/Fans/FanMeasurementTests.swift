// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures what one read of the fan source costs, and compares the speeds with the fans' own limits. It opens this
/// Mac's System Management Controller, which no ordinary test does, so it runs only when asked for:
///
///     SIGHT_MEASURE=fans swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter FanMeasurementTests
///
/// The results are printed: costs, and how many fans turn within their limits, never a speed. The figures in
/// docs/engineering/vitals/fans.md come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "fans"))
struct FanMeasurementTests {
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)
    static let open: SMCConnection.Opener = { name throws(SMCFailure) in try SMCConnection.open(name) }

    @Test func `one read costs little`() async throws {
        var reader = try FanReader(from: Self.open)
        let count = try #require(try reader.count(), "This Mac does not say how many fans it has.")
        try #require(count > 0, "This Mac has no fans.")

        // A second apart, as the sampler reads them; on the calling thread, where the work is billed.
        var reads: [MemoryCost.Cost] = []
        for _ in 0 ..< 20 {
            try await Task.sleep(for: .seconds(1))
            try reads.append(MemoryCost.time { try reader.speeds(of: count) }.cost)
        }
        // What a request for the capabilities pays on a new connection, and the facts.
        let looks = try (0 ..< 20).map { _ in
            try MemoryCost.time {
                var reader = try FanReader(from: Self.open)
                return try reader.count().map { try reader.speeds(of: $0) }
            }.cost
        }
        let limits = try (0 ..< 20).map { _ in try MemoryCost.time { try reader.limits(of: count) }.cost }
        // The whole source, off the pool, for the whole process.
        let source = FanSource()
        _ = await source.capabilities()
        let rounds = 200
        let before = try CostRun.Usage.now()
        for _ in 0 ..< rounds {
            _ = try await source.sample(context: Self.context)
        }
        let whole = try (CostRun.Usage.now().cpuSeconds - before.cpuSeconds) / Double(rounds)

        print("Fan source cost, \(count) fans")
        print("| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |")
        print("|---|---|---|---|---|---|")
        print(MemoryCost.row("Every fan's speed, one read a second", reads))
        print(MemoryCost.row("A new connection, the number of fans and their speeds, in a row", looks))
        print(MemoryCost.row("Every fan's limits, in a row", limits))
        let cpu = reads.map(\.cpu).reduce(0, +) / Double(reads.count)
        print(String(format: "Source, reads in a row: %.3f ms of CPU a read, whole process", whole * 1000))
        print(String(format: "Share of one core: %.4f%% at 1 s, %.4f%% at 5 s", cpu * 100, cpu / 5 * 100))
        // A tenth of what NFR-1 allows the whole app at one-second reads.
        #expect(cpu < 0.001)
    }

    /// Nothing macOS ships shows a fan's speed, so there is nothing to compare one with. That each fan is stopped, or
    /// turns within the limits the same controller gives, is what can be checked at any time.
    @Test func `each fan is stopped, or turns within its limits`() async throws {
        let source = FanSource()
        try #require(await source.capabilities().isAvailable, "This Mac has no fans, or does not say how they turn.")
        let facts = try #require(try await source.readFacts() as? FanFacts)
        var turning = 0
        var stopped = 0
        for _ in 0 ..< 10 {
            let readings = try await source.sample(context: Self.context)
            for fan in facts.fans {
                let speed = try #require(readings[MetricID(FanMetric.speed, instance: .index(fan.index))])
                guard case let .known(speed) = speed, case let .known(minimum) = fan.minimum,
                      case let .known(maximum) = fan.maximum
                else {
                    Issue.record("A speed or a limit of fan \(fan.index) is unknown.")
                    continue
                }
                if speed == 0 {
                    stopped += 1
                } else {
                    turning += 1
                    // A fan that has just started, or is about to stop, passes through every speed below its minimum.
                    #expect(speed <= maximum * 1.05)
                    if speed < minimum * 0.95 {
                        print("Fan \(fan.index) turned more slowly than its minimum in one read.")
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        print("Reads of a fan: \(turning) turning, \(stopped) stopped, \(facts.fans.count) fans with both limits")
    }
}
