// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightVitals
import Testing

/// Measures what one read of the memory source costs on the Mac that runs it. It takes a minute, so it runs only when
/// asked for:
///
///     SIGHT_MEASURE=memory swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter MemoryCostTests
///
/// The reads that count are one second apart, as the sampler makes them. Back to back, the kernel answers
/// `host_statistics64` from its cache, which is cheaper. `SIGHT_MEASURE_SECONDS` sets how many spaced reads there are
/// (60 by default). The results are printed; the figures in docs/engineering/vitals/memory.md come from this test.
@Suite(.serialized, .enabled(if: MemoryCost.isRequested))
struct MemoryCostTests {
    @Test func `one read costs microseconds`() async throws {
        let context = SampleContext(time: Date(), sincePrevious: nil, isContinuous: false)
        let source = MemorySource()
        let reader = MemoryReader()
        _ = try await source.sample(context: context)

        // A read a second, as the sampler reads a watched source. Fresh from the kernel unless another program is
        // polling the same call.
        var spaced: [MemoryCost.Cost] = []
        var repeated = 0
        var previous = try reader.snapshot()
        for _ in 0 ..< MemoryCost.seconds {
            try await Task.sleep(for: .seconds(1))
            let call = try MemoryCost.time { try reader.snapshot() }
            repeated += call.value == previous ? 1 : 0
            previous = call.value
            spaced.append(call.cost)
        }

        // Many reads in a row: after the first few, the kernel's cached answer.
        let burst = try (0 ..< 20000).map { _ in try MemoryCost.time { try reader.snapshot() }.cost }
        // The formulas alone, on a fixed snapshot.
        let formulas = (0 ..< 20000).map { _ in
            MemoryCost.time { MemoryFormulas.readings(from: MemoryFixtures.typical, pressure: .known(.normal)) }.cost
        }
        let facts = (0 ..< 20000).map { _ in MemoryCost.time { source.facts() }.cost }

        print("Memory source cost")
        print("| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |")
        print("|---|---|---|---|---|---|")
        print(MemoryCost.row("Reader, one call a second (fresh)", spaced))
        print(MemoryCost.row("Reader, back to back (mostly cached)", burst))
        print(MemoryCost.row("Formulas alone", formulas))
        print(MemoryCost.row("`facts()`, physical memory kept after the first read", facts))
        print("Reads a second apart that returned the same figures as the one before: \(repeated) of \(spaced.count)")
        let cpu = spaced.map(\.cpu).reduce(0, +) / Double(max(spaced.count, 1))
        print(String(format: "Share of one core: %.5f%% at 1 s, %.6f%% at 5 s", cpu * 100, cpu / 5 * 100))

        // Far below what NFR-1 allows the whole app: under a thousandth of a core at one read a second.
        #expect(cpu < 0.001)
    }
}

enum MemoryCost {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "memory"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 60
    }

    /// What one call took: wall time and the calling thread's CPU time, in seconds.
    struct Cost {
        let wall: Double
        let cpu: Double
    }

    struct Call<Value> {
        let value: Value
        let cost: Cost
    }

    /// Runs one call and times it on the wall clock and in the thread's CPU time.
    static func time<Value>(_ body: () throws -> Value) rethrows -> Call<Value> {
        let clock = ContinuousClock()
        let cpuBefore = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let start = clock.now
        let value = try body()
        let wall = start.duration(to: clock.now) / .seconds(1)
        let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuBefore) / 1e9
        return Call(value: value, cost: Cost(wall: wall, cpu: cpu))
    }

    static func row(_ label: String, _ costs: [Cost]) -> String {
        let wall = costs.map(\.wall).sorted()
        guard !wall.isEmpty else { return "| \(label) | 0 | | | | |" }
        let mean = wall.reduce(0, +) / Double(wall.count)
        let cpu = costs.map(\.cpu).reduce(0, +) / Double(costs.count)
        return String(
            format: "| %@ | %d | %.2f µs | %.2f µs | %.2f µs | %.2f µs |",
            label, costs.count, mean * 1e6, wall[wall.count / 2] * 1e6, wall[wall.count * 99 / 100] * 1e6, cpu * 1e6
        )
    }
}
