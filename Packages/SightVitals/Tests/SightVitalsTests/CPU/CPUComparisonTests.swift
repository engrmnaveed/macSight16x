// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Compares the CPU source's whole-machine shares with `top` and `iostat` over the same interval. It starts system
/// tools and takes seconds, so it runs only when asked for:
///
///     SIGHT_MEASURE=cpu-compare swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter CPUComparisonTests
///
/// Each tool runs alone and prints a line as it takes each of its two samples; the source is read as each line
/// arrives, so both cover the same interval. `top` takes about a second to take its first sample, which is why the
/// reads follow the tool rather than the clock. `SIGHT_MEASURE_SECONDS` sets the interval (10 s by default). Start a
/// load of your own first to compare under load. The figures in docs/engineering/vitals/cpu.md §6 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "cpu-compare"))
struct CPUComparisonTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 10
    }

    @Test func `total usage agrees with top`() async throws {
        let run = try await Self.readAlong("/usr/bin/top", ["-l", "2", "-n", "0", "-s", "\(Self.seconds)"]) {
            $0.hasPrefix("CPU usage:")
        }
        // "CPU usage: 2.40% user, 2.84% sys, 94.74% idle"
        let theirs = run.line.split(separator: " ").filter { $0.hasSuffix("%") }.compactMap { Double($0.dropLast()) }
        try Self.report("top", run: run, theirs: theirs)
    }

    @Test func `total usage agrees with iostat`() async throws {
        let run = try await Self.readAlong("/usr/sbin/iostat", ["-n", "0", "-c", "2", "-w", "\(Self.seconds)"]) {
            // "  2  1 97  2.97 2.49 2.54": user, system and idle in whole percent, then the load averages.
            $0.split(separator: " ").first.flatMap { Double($0) } != nil
        }
        let theirs = run.line.split(separator: " ").prefix(3).compactMap { Double($0) }
        try Self.report("iostat", run: run, theirs: theirs)
    }

    /// Runs a tool and reads the source each time the tool prints a sample line, twice. Returns the tool's second
    /// sample line and the source's second readings.
    static func readAlong(
        _ path: String,
        _ arguments: [String],
        isSample: (String) -> Bool
    ) async throws -> (line: String, readings: MetricReadings) {
        let source = CPUSource()
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        try process.run()

        var samples = 0
        var line = ""
        var readings: MetricReadings = [:]
        for try await printed in output.fileHandleForReading.bytes.lines where isSample(printed) {
            readings = try await source.sample(context: samples == 0 ? CPUFixtures.first : CPUFixtures.continuous)
            line = printed
            samples += 1
            if samples == 2 {
                break
            }
        }
        process.waitUntilExit()
        return (line, readings)
    }

    /// Prints both sets of figures and checks they agree within 3 percentage points.
    static func report(_ tool: String, run: (line: String, readings: MetricReadings), theirs: [Double]) throws {
        // Usage, user and system; idle is what usage leaves.
        let ours = try #require(CPUFixtures.shares(run.readings, .machine)).map { $0 * 100 }
        let idle = 100 - ours[0]
        try #require(theirs.count == 3)
        let cores = run.readings.keys.filter { $0.name == CPUMetric.coreUsage }.count
        let perCore = (0 ..< cores).map { core in
            CPUFixtures.shares(run.readings, .core, .index(core)).map { String(format: "%.0f", $0[0] * 100) } ?? "?"
        }
        print("Over \(seconds) s, against \(tool):")
        print(String(
            format: "| Sight | %.2f | %.2f | %.2f | %.2f |",
            ours[1],
            ours[2],
            idle,
            ours[0]
        ))
        print(String(
            format: "| %@ | %.2f | %.2f | %.2f | %.2f |",
            tool,
            theirs[0],
            theirs[1],
            theirs[2],
            theirs[0] + theirs[1]
        ))
        print("Per core usage, %, by index: \(perCore.joined(separator: " "))")

        #expect(abs(ours[1] - theirs[0]) <= 3, "user")
        #expect(abs(ours[2] - theirs[1]) <= 3, "system")
        #expect(abs(idle - theirs[2]) <= 3, "idle")
        #expect(abs(ours[0] - theirs[0] - theirs[1]) <= 3, "usage")
    }
}
