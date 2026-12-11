// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// The provider left running: a shell the test starts, the provider's focus, runs short children without end, each
/// connecting to a listener of the test's own on 127.0.0.1 or exiting at once, while the provider looks every second
/// with the fork watch. One subscriber keeps up; another takes its events only every two minutes, so it falls behind,
/// and the table holds the exits it has still to be given. Every minute it prints, counts and sizes only: the test
/// process's memory, the table's records and exits, what the stream holds open, what the fork watch watches and polls,
/// and its counts, the notices its budget held back among them. Memory is the bytes the process's allocations hold
/// (`malloc_zone_statistics`), and beside it the footprint the system counts, which keeps freed pages until it needs
/// them. The bytes held must stay flat after the first minutes, and the exits the table keeps must stay within its
/// limit. It runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=scan-soak swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ScanSoakTests
///
/// `SIGHT_MEASURE_SECONDS` sets how long it runs (3600, the plan's hour).
@Suite(.serialized, .tags(.live))
struct ScanSoakTests {
    /// A subscriber that counts the events it takes, keeping none, and takes them only while it is let.
    final class Reader: Sendable {
        private let state = Mutex((taken: 0, isReading: true))

        /// Takes events from the stream while let, until the task is cancelled.
        func follow(_ events: AsyncStream<some Sendable>) -> Task<Void, Never> {
            Task {
                var iterator = events.makeAsyncIterator()
                while !Task.isCancelled {
                    guard state.withLock(\.isReading) else {
                        try? await Task.sleep(for: .milliseconds(100))
                        continue
                    }
                    guard await iterator.next() != nil else { return }
                    state.withLock { $0.taken += 1 }
                }
            }
        }

        func set(reading: Bool) {
            state.withLock { $0.isReading = reading }
        }

        var taken: Int {
            state.withLock(\.taken)
        }
    }

    @Test(.enabled(if: Measure.asked == "scan-soak"), .timeLimit(.minutes(120)))
    func `left running, the provider's memory stays flat and the exits it keeps stay within the limit`() async throws {
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 3600)
        let listener = try HoldingListener(hold: .milliseconds(30))
        defer { listener.stop() }
        let url = "http://127.0.0.1:\(listener.port)/"
        // Without end: a child that connects, then one that exits at once, about every 50 ms.
        let script = "read x; while :; do /usr/bin/curl -q -s -o /dev/null -m 2 \(url); /bin/sleep 0.05; done"
        let shell = try ChildProcess("/bin/sh", ["-c", script])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        let (provider, _) = try await ForkWatchMeasureTests.start(
            shell: shell,
            watched: true,
            forkWatch: true,
            state: nil
        )
        let steady = Reader()
        let lagging = Reader()
        let connections: AsyncStream<ConnectionEvent> = provider.events()
        let processes: AsyncStream<ProcessEvent> = provider.events()
        let lagged: AsyncStream<ProcessEvent> = provider.events()
        let tasks = [steady.follow(connections), steady.follow(processes), lagging.follow(lagged)]
        defer { tasks.forEach { $0.cancel() } }
        shell.send("go")
        print("scan-soak: \(seconds) s, a look every second with the fork watch, a shell running short children")
        print("scan-soak: | Minute | Allocated | Footprint | Table | Exits kept | Exits dropped at limit | Running | "
            + "Open | Watched | Polled | Children read | Left to pass | Notices held back | Held back for | Accepted |")
        var allocations: [UInt64] = []
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(seconds) {
            let minute = allocations.count + 1
            // The lagging subscriber reads for the last ten seconds of every second minute.
            try await Task.sleep(for: .seconds(minute.isMultiple(of: 2) ? 50 : 60))
            lagging.set(reading: minute.isMultiple(of: 2))
            if minute.isMultiple(of: 2) {
                try await Task.sleep(for: .seconds(10))
            }
            lagging.set(reading: false)
            await allocations.append(Self.row(minute, provider: provider, accepted: listener.accepted))
        }
        await provider.switchOff()
        Self.expectFlat(allocations)
        print("scan-soak: the steady subscriber took \(steady.taken) events, the lagging one \(lagging.taken)")
    }

    /// Prints one minute's row, holds the table's exits to their limit, and returns the bytes allocations hold.
    static func row(_ minute: Int, provider: SamplingProvider, accepted: Int) async -> UInt64 {
        let state = await provider.state
        let watch = await provider.forkWatchState
        let allocated = allocated()
        print(String(
            format: "scan-soak: | %d | %.1f MB | %.1f MB | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %lld ms "
                + "| %d |",
            minute, Double(allocated) / 1_048_576, Double(footprint()) / 1_048_576, state.table.count,
            state.table.exitedCount,
            state.table.exitsDroppedAtLimit, state.runningProcesses.count, state.openConnections.count,
            watch.watched.count, watch.polled.count, Int(watch.counts.childrenRead),
            Int(watch.counts.childrenLeftToPass), Int(watch.counts.noticesHeldBack),
            Measure.milliseconds(watch.counts.noticesHeldBackFor), accepted
        ))
        #expect(state.table.exitedCount <= state.table.exitedLimit)
        return allocated
    }

    /// Flat: after the first two minutes, the most allocations hold is within 10% (and at least 4 MB) of the third
    /// minute's.
    static func expectFlat(_ allocated: [UInt64]) {
        guard allocated.count >= 3 else { return }
        let settled = allocated[2]
        let largest = allocated[2...].max() ?? settled
        let margin = max(settled / 10, 4 * 1_048_576)
        print(String(
            format: "scan-soak: allocated at minute 3 %.1f MB, the most from then on %.1f MB",
            Double(settled) / 1_048_576, Double(largest) / 1_048_576
        ))
        #expect(largest <= settled + margin, "memory stays flat")
    }

    /// The bytes the process's allocations hold now, in every malloc zone.
    static func allocated() -> UInt64 {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return UInt64(statistics.size_in_use)
    }

    /// The test process's memory footprint, as the system counts it (`ri_phys_footprint`).
    static func footprint() -> UInt64 {
        var info = rusage_info_v4()
        // The call writes one `rusage_info_v4` into `info`.
        let read = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return read == 0 ? info.ri_phys_footprint : 0
    }
}
