// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures the per-process reader on this Mac: the scale of its CPU times, the cost of one pass, and the cost of the
/// sampler at its intervals. It runs for minutes, so only when asked for:
///
///     SIGHT_MEASURE=processes swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter ProcessCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each sampler run (120 by default; 300 for the figures). The figures in
/// docs/engineering/vitals/processes.md §5 and §6 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "processes"))
struct ProcessCostTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 120
    }

    @Test func `CPU time reads as wall time for one busy thread`() throws {
        let system = LibprocSystem()
        for seconds in [1, 3, 10] {
            guard case let .found(before) = system.usage(of: getpid()) else { throw CostRun.Failure.usageUnreadable }
            let ownBefore = Self.getrusageSeconds()
            let start = ContinuousClock.now
            var spins: UInt64 = 0
            while start.duration(to: .now) < .seconds(seconds) {
                spins &+= 1
            }
            let wall = start.duration(to: .now) / .seconds(1)
            guard case let .found(after) = system.usage(of: getpid()) else { throw CostRun.Failure.usageUnreadable }
            let libproc = Double(after.cpuTime - before.cpuTime) / 1e9
            let getrusage = Self.getrusageSeconds() - ownBefore
            print(String(
                format: "| %d s busy | %.3f s wall | %.3f s, proc_pid_rusage | %.3f s, getrusage | %.3f cores |",
                seconds, wall, libproc, getrusage, libproc / wall
            ))
            #expect(spins > 0)
            #expect(abs(libproc - wall) / wall < 0.05)
            #expect(abs(libproc - getrusage) / getrusage < 0.01)
        }
    }

    @Test func `one pass costs little`() async throws {
        let reader = LibprocProcessReader()
        let cold = try CostRun.Usage.now().cpuSeconds
        let first = try await reader.read()
        let coldCost = try CostRun.Usage.now().cpuSeconds - cold
        let passes = 500
        var timings: [Double] = []
        let before = try CostRun.Usage.now()
        for _ in 0 ..< passes {
            let start = ContinuousClock.now
            _ = try await reader.read()
            timings.append(start.duration(to: .now) / .seconds(1))
        }
        let cpu = try CostRun.Usage.now().cpuSeconds - before.cpuSeconds
        timings.sort()
        print("Processes listed \(first.coverage.listed), read \(first.coverage.read), not readable "
            + "\(first.coverage.notReadable), exited \(first.coverage.exited)")
        print(String(format: "| First pass (no paths held) | %.3f ms CPU |", coldCost * 1000))
        print(String(
            format: "| Later passes, %d | %.3f ms CPU | wall median %.3f ms, 90th %.3f ms, longest %.3f ms |",
            passes, cpu / Double(passes) * 1000, timings[passes / 2] * 1000, timings[passes * 9 / 10] * 1000,
            (timings.last ?? 0) * 1000
        ))
        let builder = try Self.measureBuilder(reader)
        print(String(format: "| Snapshot from two passes (no system calls) | %.3f ms CPU |", builder * 1000))
        #expect(cpu / Double(passes) < 0.01)
    }

    @Test func `the sampler costs little at its intervals`() async throws {
        let idle = try await CostRun.measure(seconds: Self.seconds)
        let sampler = ProcessSampler()
        let task = Task { await sampler.run() }
        try await Task.sleep(for: .seconds(32))
        let background = try await CostRun.measure(seconds: Self.seconds)
        await sampler.setWatched(true)
        try await Task.sleep(for: .seconds(4))
        let watched = try await CostRun.measure(seconds: Self.seconds)
        await sampler.setWatched(false)
        task.cancel()
        await task.value
        print("| Run | CPU | Share of one core | Interrupt wakeups per second | Package idle wakeups per second | — |")
        print(idle.row("Test process idle, no sampler"))
        print(background.row("Sampler, nobody watching (30 s)"))
        print(watched.row("Sampler, watched (2 s)"))
        #expect(watched.coreShare < 0.005)
        #expect(background.coreShare < 0.001)
    }

    /// CPU per snapshot made from two live passes, without the passes.
    static func measureBuilder(_: LibprocProcessReader) throws -> Double {
        let context = SampleContext(time: .now, sincePrevious: .seconds(2), isContinuous: true)
        return try Self.measureCPU(repeats: 200) { (first: ProcessPass, second: ProcessPass) in
            _ = ProcessSnapshotBuilder.snapshot(previous: first, current: second, context: context)
        } passes: {
            var cache = ProcessIdentityCache()
            let system = LibprocSystem()
            let user = geteuid()
            let first = try #require(ProcessPassReader.read(from: system, user: user, scope: .sameUser, cache: &cache))
            let second = try #require(ProcessPassReader.read(from: system, user: user, scope: .sameUser, cache: &cache))
            return (first, second)
        }
    }

    static func measureCPU(
        repeats: Int,
        _ body: (ProcessPass, ProcessPass) -> Void,
        passes: () throws -> (ProcessPass, ProcessPass)
    ) throws -> Double {
        let (first, second) = try passes()
        let before = try CostRun.Usage.now().cpuSeconds
        for _ in 0 ..< repeats {
            body(first, second)
        }
        return try (CostRun.Usage.now().cpuSeconds - before) / Double(repeats)
    }

    /// This process's CPU time so far, from `getrusage(2)`, whose times are plain seconds and microseconds.
    static func getrusageSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
        return user + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }
}
