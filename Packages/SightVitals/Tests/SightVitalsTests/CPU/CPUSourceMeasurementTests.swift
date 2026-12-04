// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures the CPU source on this Mac: what one read costs, and how its figures compare with `top` and `iostat`
/// over the same interval. It reads for minutes and starts system tools, so it runs only when asked for:
///
///     SIGHT_MEASURE=cpu swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter CPUSourceMeasurementTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of the sampler run (60 by default) and of the comparison (5 by default).
/// Start a load of your own before the comparison to compare under load. The figures in
/// docs/engineering/vitals/cpu.md come from this test.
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

    @Test func `total usage agrees with top and iostat over the same interval`() async throws {
        let seconds = Self.seconds ?? 5
        let source = CPUSource()
        let top = try Self.start("/usr/bin/top", ["-l", "2", "-n", "0", "-s", "\(seconds)"])
        let iostat = try Self.start("/usr/sbin/iostat", ["-n", "0", "-c", "2", "-w", "\(seconds)"])
        _ = try await source.sample(context: CPUFixtures.first)
        let topOutput = Self.finish(top)
        let iostatOutput = Self.finish(iostat)
        let readings = try await source.sample(context: CPUFixtures.continuous)

        let mine = try #require(CPUFixtures.shares(readings, .machine))
        let topLine = try #require(topOutput.split(separator: "\n").last { $0.hasPrefix("CPU usage:") })
        let topShares = Self.percentages(in: topLine)
        let iostatLine = try #require(iostatOutput.split(separator: "\n").last)
        let iostatShares = iostatLine.split(separator: " ").prefix(3).compactMap { Double($0) }

        print("Over \(seconds) s:")
        print(String(
            format: "| Sight | %.2f%% user | %.2f%% system | %.2f%% idle | %.2f%% usage |",
            mine[1] * 100,
            mine[2] * 100,
            mine[3] * 100,
            mine[0] * 100
        ))
        print("| top | \(topLine) |")
        print("| iostat | \(iostatLine) |")
        let cores = readings.keys.filter { $0.name == CPUMetric.coreUsage }.count
        let perCore = (0 ..< cores).map { core in
            CPUFixtures.shares(readings, .core, .index(core)).map { String(format: "%.0f", $0[0] * 100) } ?? "?"
        }
        print("Per core usage, %, by index: \(perCore.joined(separator: " "))")

        try #require(topShares.count == 3)
        #expect(abs(mine[1] * 100 - topShares[0]) <= 3)
        #expect(abs(mine[2] * 100 - topShares[1]) <= 3)
        #expect(abs(mine[3] * 100 - topShares[2]) <= 3)
        if iostatShares.count == 3 {
            #expect(abs(mine[0] * 100 - (iostatShares[0] + iostatShares[1])) <= 3)
        }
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

    /// Starts a system tool with fixed arguments and collects what it prints.
    static func start(_ path: String, _ arguments: [String]) throws -> (Process, Pipe) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        try process.run()
        return (process, output)
    }

    /// Waits for a tool to end and returns what it printed.
    static func finish(_ run: (Process, Pipe)) -> String {
        let data = run.1.fileHandleForReading.readDataToEndOfFile()
        run.0.waitUntilExit()
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// The three percentages in `top`'s line "CPU usage: 2.40% user, 2.84% sys, 94.74% idle".
    static func percentages(in line: Substring) -> [Double] {
        line.split(separator: " ").filter { $0.hasSuffix("%") }.compactMap { Double($0.dropLast()) }
    }
}
