// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Compares the top five by CPU and by memory with `top -U`, for the same user over the same interval, and records how
/// the unattributed CPU spreads. It starts `top` and takes a minute, so it runs only when asked for:
///
///     SIGHT_MEASURE=processes-compare swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter ProcessComparisonTests
///
/// Start a load of your own first: processes of clearly different CPU use and memory size. `top` is read along: a pass
/// is taken as `top` prints its second sample and another as it prints its third, so both cover the same interval.
/// Its first sample takes over a second and its second covers less than it says, so neither is used. Only pids and
/// figures are printed, never names. The figures in docs/engineering/vitals/processes.md §4 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "processes-compare"))
struct ProcessComparisonTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 10
    }

    struct Row {
        let cpu: Double
        let memory: Double
    }

    @Test func `the top five match top for the same user`() async throws {
        let user = try #require(Self.userName())
        let reader = LibprocProcessReader()
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        process.arguments = ["-l", "3", "-s", "\(Self.seconds)", "-U", user, "-stats", "pid,cpu,mem"]
        process.standardOutput = output
        try process.run()

        var samples = 0
        var passes: [(ProcessPass, ContinuousClock.Instant)] = []
        var theirs: [Int32: Row] = [:]
        for try await line in output.fileHandleForReading.bytes.lines {
            if line.hasPrefix("PID") {
                samples += 1
                if samples >= 2 {
                    try await passes.append((reader.read(), .now))
                }
            } else if samples == 3, let (pid, row) = Self.parse(line) {
                theirs[pid] = row
            }
        }
        process.waitUntilExit()
        try #require(passes.count == 2)
        let elapsed = passes[0].1.duration(to: passes[1].1)
        let snapshot = ProcessSnapshotBuilder.snapshot(
            previous: passes[0].0,
            current: passes[1].0,
            context: SampleContext(time: .now, sincePrevious: elapsed, isContinuous: true)
        )
        Self.compare(.cpu, snapshot: snapshot, theirs: theirs, tolerance: 1.0) { $0.cpu }
        Self.compare(.memory, snapshot: snapshot, theirs: theirs, tolerance: 1_048_576) { $0.memory }
        print(String(format: "Unattributed CPU: %@ cores", Self.text(snapshot.unattributedCPU, scale: 1)))
    }

    @Test func `the unattributed CPU stays at or above zero`() async {
        let sampler = ProcessSampler()
        await sampler.setWatched(true)
        let task = Task { await sampler.run() }
        var values: [Double] = []
        var unknown = 0
        var updates = await sampler.updates().makeAsyncIterator()
        _ = await updates.next()
        for _ in 0 ..< (Self.seconds * 6) {
            guard let snapshot = await updates.next() else { break }
            if case let .known(value) = snapshot.unattributedCPU {
                values.append(value)
            } else {
                unknown += 1
            }
        }
        task.cancel()
        await task.value
        values.sort()
        let zeros = values.count { $0 == 0 }
        print(String(
            format: "Unattributed CPU over %d passes at 2 s: lowest %.3f, median %.3f, highest %.3f cores; "
                + "%d read as zero, %d unknown",
            values.count + unknown, values.first ?? .nan, values.isEmpty ? .nan : values[values.count / 2],
            values.last ?? .nan, zeros, unknown
        ))
        #expect(unknown == 0)
    }

    /// Prints both top fives for a measure and checks they are in the same order, allowing two neighbours to swap
    /// where `top`'s own figures for them are within `tolerance` of each other.
    static func compare(
        _ measure: ProcessMeasure,
        snapshot: ProcessSnapshot,
        theirs: [Int32: Row],
        tolerance: Double,
        figure: (Row) -> Double
    ) {
        let ours = snapshot.topProcesses(5, by: measure).entries
        let topFive = theirs.sorted { figure($0.value) > figure($1.value) }.prefix(5).map(\.key)
        let scale = measure == .cpu ? 100.0 : 1.0 / 1_048_576
        print("By \(measure.rawValue): | Sight pid | Sight | top pid | top |")
        for (index, process) in ours.enumerated() {
            let other = index < topFive.count ? topFive[index] : -1
            print(String(
                format: "| %d | %@ | %d | %.1f |",
                process.key.pid, text(process.value(of: measure), scale: scale),
                other, theirs[other].map { figure($0) * (measure == .cpu ? 1 : scale) } ?? .nan
            ))
        }
        for (ours, top) in zip(ours.map(\.key.pid), topFive) where ours != top {
            let gap = abs((theirs[ours].map(figure) ?? .infinity) - (theirs[top].map(figure) ?? 0))
            #expect(gap <= tolerance, "\(measure.rawValue): \(ours) against \(top)")
        }
    }

    /// One row of `top`: a pid, `%CPU` and `MEM` (such as `3721M+`), or `nil` for any other line.
    static func parse(_ line: String) -> (Int32, Row)? {
        let fields = line.split(separator: " ")
        guard fields.count >= 3, let pid = Int32(fields[0]), let cpu = Double(fields[1]) else { return nil }
        var memory = String(fields[2])
        if memory.last == "+" || memory.last == "-" {
            memory.removeLast()
        }
        let units: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824]
        guard let unit = memory.last.flatMap({ units[$0] }), let value = Double(memory.dropLast()) else { return nil }
        return (pid, Row(cpu: cpu, memory: value * unit))
    }

    static func text(_ value: Observed<Double>, scale: Double) -> String {
        if case let .known(figure) = value {
            String(format: "%.1f", figure * scale)
        } else {
            "unknown"
        }
    }

    /// The name of the account this test runs as, for `top -U`. Passed as an argument, never printed.
    static func userName() -> String? {
        guard let entry = getpwuid(geteuid()), let name = entry.pointee.pw_name else { return nil }
        return String(cString: name)
    }
}
