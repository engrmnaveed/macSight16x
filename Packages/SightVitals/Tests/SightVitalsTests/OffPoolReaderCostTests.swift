// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures what the off-pool reader adds to healthy reads: the wakeups of reads that do not overlap and of reads
/// that do, and the memory left after many reads. It takes over a minute, so it runs only when asked for:
///
///     SIGHT_MEASURE=offpool swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter OffPoolReaderCostTests
///
/// Nothing is asserted beyond the reads working: the figures are printed, and docs/engineering/vitals/disk.md §3
/// records them.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "offpool"))
struct OffPoolReaderCostTests {
    /// What is read before each pause.
    enum Reads {
        /// Nothing.
        case none
        /// One quick read.
        case one
        /// Two reads at once: the second joins the line while the first runs, as when two sources that share a
        /// reader are due on the same wakeup, so the reader sets its timer and cancels it.
        case overlapping
    }

    @Test func `what the reader adds when reads do not overlap, and when they do`() async throws {
        // Twelve pauses of two seconds at the standard patience: with no read, one read, and two overlapping reads.
        let idle = try await Self.wakeups(pauses: 12, reading: .none)
        let single = try await Self.wakeups(pauses: 12, reading: .one)
        let overlapping = try await Self.wakeups(pauses: 12, reading: .overlapping)
        print("| Run | Interrupt wakeups | Package idle wakeups |")
        print("|---|---|---|")
        print("| 12 pauses of 2 s, no read | \(idle.interrupt) | \(idle.idle) |")
        print("| 12 pauses of 2 s, one quick read before each | \(single.interrupt) | \(single.idle) |")
        print("| 12 pauses of 2 s, two overlapping reads before each | \(overlapping.interrupt) | "
            + "\(overlapping.idle) |")

        // 200,000 quick reads one after another, at a patience of an hour, and the memory still held after them.
        let reader = OffPoolReader(label: "cost", patience: .seconds(3600))
        let before = try Self.footprint()
        for value in 0 ..< 200_000 {
            _ = try await reader.run { () throws(SampleFailure) in value }
        }
        let after = try Self.footprint()
        print("200,000 reads at a patience of an hour: physical footprint grew by "
            + String(format: "%.1f MB", Double(Int64(after) - Int64(before)) / 1_000_000))
    }

    @Test func `what a read through the reader costs beside a bare queue`() async throws {
        let reader = OffPoolReader(label: "cost")
        let queue = DispatchQueue(label: "cost.bare", qos: .utility)
        let rounds = 50000
        let bare = try await Self.cpu(rounds: rounds) {
            _ = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: 1) }
            }
        }
        let through = try await Self.cpu(rounds: rounds) {
            _ = try await reader.run { () throws(SampleFailure) in 1 }
        }
        print("| One read that does nothing | Rounds | CPU per read |")
        print("|---|---|---|")
        print(String(format: "| On a bare queue, resumed by a continuation | %d | %.2f µs |", rounds, bare * 1_000_000))
        print(String(format: "| Through the reader, nobody waiting | %d | %.2f µs |", rounds, through * 1_000_000))
    }

    // MARK: - Helpers

    /// Two reads at once. The first keeps its thread busy for about 50 µs, without sleeping, so the second joins
    /// the line behind it and the read itself causes no wakeup.
    static func overlappingReads(on reader: OffPoolReader) async throws {
        async let first = reader.run { () throws(SampleFailure) -> Int in
            let end = DispatchTime.now() + .microseconds(50)
            while DispatchTime.now() < end {}
            return 1
        }
        async let second = reader.run { () throws(SampleFailure) in 2 }
        _ = try await (first, second)
    }

    /// This process's CPU seconds per round of `body`.
    static func cpu(rounds: Int, _ body: () async throws -> Void) async throws -> Double {
        let before = try CostRun.Usage.now()
        for _ in 0 ..< rounds {
            try await body()
        }
        let after = try CostRun.Usage.now()
        return (after.cpuSeconds - before.cpuSeconds) / Double(rounds)
    }

    /// This process's wakeups over `pauses` pauses of two seconds, with the given reads before each pause.
    static func wakeups(pauses: Int, reading: Reads) async throws -> (interrupt: UInt64, idle: UInt64) {
        let reader = OffPoolReader(label: "cost")
        let before = try CostRun.Usage.now()
        for value in 0 ..< pauses {
            switch reading {
            case .none: break
            case .one: _ = try await reader.run { () throws(SampleFailure) in value }
            case .overlapping: try await overlappingReads(on: reader)
            }
            try await Task.sleep(for: .seconds(2))
        }
        let after = try CostRun.Usage.now()
        return (after.interruptWakeups - before.interruptWakeups, after.idleWakeups - before.idleWakeups)
    }

    /// This process's physical footprint in bytes, from `proc_pid_rusage`.
    static func footprint() throws -> UInt64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { throw CostRun.Failure.usageUnreadable }
        return info.ri_phys_footprint
    }
}
