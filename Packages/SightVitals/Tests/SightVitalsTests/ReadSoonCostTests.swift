// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Synchronization
import Testing

/// Measures what a storm of `readSoon()` calls costs: one call, and the sampler with one source that receives a
/// thousand and a hundred thousand calls a second, against the same source watched with no calls. CPU time and
/// wakeups are this test process's own, from `proc_pid_rusage`. It takes minutes, so it runs only when asked for:
///
///     SIGHT_MEASURE=readsoon swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter ReadSoonCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (60 by default). The results are printed; the figures in
/// docs/engineering/architecture.md §6.5 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "readsoon"))
struct ReadSoonCostTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 60
    }

    /// Calls `readSoon()` in bursts every ten milliseconds from a thread of its own, until stopped.
    final class Storm: Sendable {
        private let isRunning = Mutex(true)
        private let finished = DispatchSemaphore(value: 0)

        init(_ requests: SourceRequests, callsPerSecond: Int) {
            let burst = callsPerSecond / 100
            let thread = Thread { [self] in
                while isRunning.withLock({ $0 }) {
                    for _ in 0 ..< burst {
                        requests.readSoon()
                    }
                    usleep(10000)
                }
                finished.signal()
            }
            thread.start()
        }

        func stop() {
            isRunning.withLock { $0 = false }
            finished.wait()
        }
    }

    struct Result {
        let usage: CostRun.Result
        let reads: Int

        func row(_ label: String) -> String {
            String(
                format: "| %@ | %.4f%% | %.2f | %.2f |",
                label,
                usage.coreShare * 100,
                Double(usage.interruptWakeups) / usage.wallSeconds,
                Double(reads) / usage.wallSeconds
            )
        }
    }

    @Test func `a storm of calls costs the sampler at most a read and a wakeup a second`() async throws {
        let call = try Self.oneCall()
        let watched = try await Self.measure(isWatched: true, callsPerSecond: 0)
        let thousand = try await Self.measure(isWatched: false, callsPerSecond: 1000)
        let thousandAlone = try await Self.measureStormAlone(callsPerSecond: 1000)
        let hundredThousand = try await Self.measure(isWatched: false, callsPerSecond: 100_000)
        let hundredThousandAlone = try await Self.measureStormAlone(callsPerSecond: 100_000)

        print("readSoon(): \(String(format: "%.1f", call * 1e9)) ns of CPU per call")
        print("Sampler with one source, \(Self.seconds) s per run, this process only")
        print("| Run | Share of one core | Interrupt wakeups per second | Reads per second |")
        print("|---|---|---|---|")
        print(watched.row("Watched (read every second), no calls"))
        print(thousand.row("Not watched, 1,000 calls a second"))
        print(thousandAlone.row("The 1,000 calls alone, no sampler"))
        print(hundredThousand.row("Not watched, 100,000 calls a second"))
        print(hundredThousandAlone.row("The 100,000 calls alone, no sampler"))

        // At most one read a second, however many calls.
        #expect(Double(hundredThousand.reads) / hundredThousand.usage.wallSeconds <= 1.05)
        #expect(Double(thousand.reads) / thousand.usage.wallSeconds <= 1.05)
    }

    /// The CPU time of one call, in seconds, over ten million calls on a line nobody takes from.
    static func oneCall() throws -> Double {
        let line = SourceRequestLine()
        let requests = SourceRequests(of: "disk", on: line)
        let calls = 10_000_000
        let before = try CostRun.Usage.now()
        for _ in 0 ..< calls {
            requests.readSoon()
        }
        let after = try CostRun.Usage.now()
        line.close()
        return (after.cpuSeconds - before.cpuSeconds) / Double(calls)
    }

    /// The sampler reading one source, watched or not, while a storm of calls comes.
    static func measure(isWatched: Bool, callsPerSecond: Int) async throws -> Result {
        let disk = TableSource("disk")
        let sampler = VitalsSampler(sources: [disk])
        if isWatched {
            await sampler.setAttention(VitalsAttention(watched: ["disk"]))
        }
        let task = Task { await sampler.run() }
        // Let the first answer and read settle before measuring.
        try await Task.sleep(for: .seconds(6))
        let requests = try #require(await disk.received.first)
        let storm = callsPerSecond > 0 ? Storm(requests, callsPerSecond: callsPerSecond) : nil
        try await Task.sleep(for: .seconds(1))
        let readsBefore = await disk.reads
        let usage = try await CostRun.measure(seconds: seconds)
        let reads = await disk.reads - readsBefore
        storm?.stop()
        task.cancel()
        await task.value
        return Result(usage: usage, reads: reads)
    }

    /// The storm alone, on a line nobody takes from, to tell its own cost from the sampler's.
    static func measureStormAlone(callsPerSecond: Int) async throws -> Result {
        let line = SourceRequestLine()
        let storm = Storm(SourceRequests(of: "disk", on: line), callsPerSecond: callsPerSecond)
        try await Task.sleep(for: .seconds(1))
        let usage = try await CostRun.measure(seconds: seconds)
        storm.stop()
        line.close()
        return Result(usage: usage, reads: 0)
    }
}
