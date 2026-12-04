// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures what the CPU source costs on this Mac. It reads for minutes, so it runs only when asked for:
///
///     SIGHT_MEASURE=cpu swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter CPUSourceMeasurementTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of the sampler run (60 by default). The figures in
/// docs/engineering/vitals/cpu.md §7 come from this test; `CPUComparisonTests` has the comparison with system tools.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "cpu"))
struct CPUSourceMeasurementTests {
    static var seconds: Int? {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init)
    }

    @Test func `one read costs little`() async throws {
        let source = CPUSource()
        _ = try await source.sample(context: CPUFixtures.first)
        let reads = 20000

        let readerOnly = try Self.measure(reads: reads) { _ = CPUReader.snapshot() }
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< reads {
            _ = try await source.sample(context: CPUFixtures.continuous)
        }
        let wall = start.duration(to: .now) / .seconds(1)
        let cpu = try CostRun.Usage.now().cpuSeconds - before.cpuSeconds

        print("CPU source, \(reads) reads in a row")
        print("| What | CPU per read | Wall per read | Share of one core at one read a second |")
        print("|---|---|---|---|")
        print(Self.row("System calls only", cpu: readerOnly.cpu, wall: readerOnly.wall, reads: reads))
        print(Self.row("Whole read (`sample(context:)`)", cpu: cpu, wall: wall, reads: reads))
        #expect(cpu / Double(reads) < 0.001)
    }

    @Test func `the sampler reading the source every second costs little`() async throws {
        let seconds = Self.seconds ?? 60
        let idle = try await CostRun.measure(seconds: seconds)

        let source = CPUSource()
        let sampler = VitalsSampler(sources: [source])
        await sampler.setAttention(VitalsAttention(watched: [source.id]))
        let task = Task { await sampler.run() }
        try await Task.sleep(for: .seconds(3))
        let from = Date.now
        let watched = try await CostRun.measure(seconds: seconds)
        task.cancel()
        await task.value
        let reads = await sampler.points(of: MetricID(CPUMetric.usage), since: from).count

        print("Sampler with the CPU source alone, watched, \(seconds) s, \(reads) reads")
        print(String(format: "| Test process idle | %.4f%% |", idle.coreShare * 100))
        print(String(format: "| Sampler and CPU source, every second | %.4f%% |", watched.coreShare * 100))
        #expect(watched.coreShare < 0.002)
    }

    // MARK: Helpers

    static func measure(reads: Int, _ body: () -> Void) throws -> (cpu: Double, wall: Double) {
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< reads {
            body()
        }
        let wall = start.duration(to: .now) / .seconds(1)
        return try (CostRun.Usage.now().cpuSeconds - before.cpuSeconds, wall)
    }

    static func row(_ label: String, cpu: Double, wall: Double, reads: Int) -> String {
        String(
            format: "| %@ | %.1f µs | %.1f µs | %.4f%% |",
            label,
            cpu / Double(reads) * 1e6,
            wall / Double(reads) * 1e6,
            cpu / Double(reads) * 100
        )
    }
}
