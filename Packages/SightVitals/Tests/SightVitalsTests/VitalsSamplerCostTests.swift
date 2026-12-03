// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightVitals
import Testing

/// Measures the sampler alone: the CPU time and wakeups of this test process while the sampler reads stand-in
/// sources that do nothing. It takes minutes, so it runs only when asked for:
///
///     SIGHT_MEASURE=sampler swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter VitalsSamplerCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (180 by default), and `SIGHT_MEASURE_METRICS` the number of
/// readings each of the seven sources returns (20 by default). The results are printed; the figures in
/// docs/engineering/architecture.md §6.5 come from this test.
@Suite(.serialized, .enabled(if: CostRun.isRequested))
struct VitalsSamplerCostTests {
    @Test func `the sampler alone costs almost nothing`() async throws {
        let seconds = CostRun.seconds
        let idle = try await CostRun.measure(seconds: seconds)
        let watched = try await CostRun.measureSampler(seconds: seconds, isWatched: true)
        let background = try await CostRun.measureSampler(seconds: seconds, isWatched: false)

        print("Sampler cost: \(CostRun.sources) sources of \(CostRun.metrics) metrics, \(seconds) s per run")
        print("| Run | CPU time | Share of one core | Interrupt wakeups per second | Package idle wakeups per second |"
            + " Reads per source |")
        print("|---|---|---|---|---|---|")
        print(idle.row("Test process idle, no sampler"))
        print(watched.row("Sampler, all sources watched (1 s)"))
        print(background.row("Sampler, nothing watched (5 s)"))

        // Negligible: under a tenth of NFR-1's budget for the whole app at each rate.
        #expect(watched.coreShare < 0.001)
        #expect(background.coreShare < 0.0005)
    }
}

enum CostRun {
    static let sources = 7

    static var metrics: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_METRICS"].flatMap(Int.init) ?? 20
    }

    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "sampler"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 180
    }

    struct Result {
        let cpuSeconds: Double
        let wallSeconds: Double
        let interruptWakeups: UInt64
        let idleWakeups: UInt64
        let readsPerSource: Int?

        var coreShare: Double {
            cpuSeconds / wallSeconds
        }

        func row(_ label: String) -> String {
            String(
                format: "| %@ | %.1f ms | %.4f%% | %.2f | %.2f | %@ |",
                label,
                cpuSeconds * 1000,
                coreShare * 100,
                Double(interruptWakeups) / wallSeconds,
                Double(idleWakeups) / wallSeconds,
                readsPerSource.map(String.init) ?? "—"
            )
        }
    }

    /// This process's usage while it waits, doing nothing else.
    static func measure(seconds: Int) async throws -> Result {
        let before = try Usage.now()
        let start = ContinuousClock.now
        try await Task.sleep(for: .seconds(seconds))
        let after = try Usage.now()
        return Result(
            cpuSeconds: after.cpuSeconds - before.cpuSeconds,
            wallSeconds: start.duration(to: .now).seconds,
            interruptWakeups: after.interruptWakeups - before.interruptWakeups,
            idleWakeups: after.idleWakeups - before.idleWakeups,
            readsPerSource: nil
        )
    }

    /// This process's usage while the sampler reads quiet sources.
    static func measureSampler(seconds: Int, isWatched: Bool) async throws -> Result {
        let quiet = (0 ..< sources).map { QuietSource($0, metrics: metrics) }
        let sampler = VitalsSampler(sources: quiet)
        if isWatched {
            await sampler.setAttention(VitalsAttention(watched: Set(quiet.map(\.id))))
        }
        let task = Task { await sampler.run() }
        // Let the first reads and allocations settle before measuring.
        try await Task.sleep(for: .seconds(6))
        let from = Date.now
        let result = try await measure(seconds: seconds)
        task.cancel()
        await task.value
        // Reads are counted from the first source's first metric, so a run without readings has no count.
        let reads = await sampler.points(of: quiet[0].firstMetric, since: from).count
        return Result(
            cpuSeconds: result.cpuSeconds,
            wallSeconds: result.wallSeconds,
            interruptWakeups: result.interruptWakeups,
            idleWakeups: result.idleWakeups,
            readsPerSource: metrics > 0 ? reads : nil
        )
    }

    enum Failure: Error {
        case usageUnreadable
    }

    /// CPU time and wakeups of this process so far, from `proc_pid_rusage`. The two wakeup counters are kept apart:
    /// whether package idle wakeups are also counted as interrupt wakeups is not documented.
    struct Usage {
        let cpuSeconds: Double
        let interruptWakeups: UInt64
        let idleWakeups: UInt64

        static func now() throws -> Usage {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { throw Failure.usageUnreadable }
            // The CPU times are in Mach time units, which are not nanoseconds on Apple silicon.
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            let units = Double(info.ri_user_time) + Double(info.ri_system_time)
            let nanoseconds = units * Double(timebase.numer) / Double(timebase.denom)
            return Usage(
                cpuSeconds: nanoseconds / 1e9,
                interruptWakeups: info.ri_interrupt_wkups,
                idleWakeups: info.ri_pkg_idle_wkups
            )
        }
    }
}

private extension Duration {
    var seconds: Double {
        self / .seconds(1)
    }
}
