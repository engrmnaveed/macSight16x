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
/// and the table holds the exits it has still to be given. Every minute it prints counts, sizes, durations and
/// processor time only: the test process's memory and the processor time it used that minute, the table's records and
/// exits, what the stream holds open, what the fork watch watches and polls, its rounds, reads and counts (the notices
/// its budget held back among them), and the provider's status (its reading, quiet or not, and the counts beside the
/// unreadable processes). Memory is the bytes the process's allocations hold (`malloc_zone_statistics`), and beside it
/// the footprint the system counts, which keeps freed pages until it needs them. Processor time is the test process's
/// own (`getrusage`): the provider, its fork watch, the two subscribers and the listener, not the shell and its
/// children. The bytes held must stay flat after the first minutes, and the exits the table keeps must stay within its
/// limit; the processor time is recorded, not judged, for the test Mac's figures. It runs only when asked for, in a
/// release build:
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

    /// Where the last minute's row left the counts that grow, so the next row prints what each minute added.
    struct Mark {
        var cpu: Double
        var taken: ContinuousClock.Instant
        var rounds: UInt64
        var reads: UInt64
    }

    /// What one minute's row found.
    struct Minute {
        var allocated: UInt64
        var share: Double
        var reading: SamplingStatus.Reading
    }

    @Test(.enabled(if: Measure.asked == "scan-soak"), .timeLimit(.minutes(120)))
    func `left running, the provider's memory stays flat and the exits it keeps stay within the limit`() async throws {
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 3600)
        let listener = try HoldingListener(hold: .milliseconds(30))
        defer { listener.stop() }
        let shell = try ChildProcess("/bin/sh", ["-c", Self.script(url: "http://127.0.0.1:\(listener.port)/")])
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
        Self.printHeader(seconds: seconds)
        var minutes: [Minute] = []
        let start = ContinuousClock.now
        let counts = await provider.forkWatchCounts
        let first = Mark(cpu: Usage.now().cpu, taken: start, rounds: counts.rounds, reads: counts.reads)
        var mark = first
        while ContinuousClock.now - start < .seconds(seconds) {
            let minute = minutes.count + 1
            // The lagging subscriber reads for the last ten seconds of every second minute.
            try await Task.sleep(for: .seconds(minute.isMultiple(of: 2) ? 50 : 60))
            lagging.set(reading: minute.isMultiple(of: 2))
            if minute.isMultiple(of: 2) {
                try await Task.sleep(for: .seconds(10))
            }
            lagging.set(reading: false)
            await minutes.append(Self.row(minute, provider: provider, accepted: listener.accepted, since: &mark))
        }
        Self.printSummary(since: first, minutes: minutes)
        await provider.switchOff()
        Self.expectFlat(minutes.map(\.allocated))
        print("scan-soak: the steady subscriber took \(steady.taken) events, the lagging one \(lagging.taken)")
    }

    /// The helper shell's script: once told to go, a child that connects to `url`, then one that exits at once, about
    /// every 50 ms, for as long as its parent, the test process, is there. A read that fails, its input closed before
    /// it was told to go, ends it; so does the test process's end, even one without its cleanup.
    static func script(url: String) -> String {
        "read x || exit 1; while kill -0 $PPID 2>/dev/null; do /usr/bin/curl -q -s -o /dev/null -m 2 \(url); "
            + "/bin/sleep 0.05; done"
    }

    @Test func `the helper shell waits to be told to go, and ends when its input closes or the test process is gone`() {
        let script = Self.script(url: "http://127.0.0.1:9/")
        // A failed read ends the shell; it does not fall through into the loop.
        #expect(script.hasPrefix("read x || exit 1; "))
        // The loop goes on only while its parent, the test process, is there.
        #expect(script.contains("while kill -0 $PPID 2>/dev/null; do "))
        #expect(!script.contains("while :"))
    }

    @Test(.timeLimit(.minutes(10)))
    func `the helper shell exits when its input closes before it is told to go`() async throws {
        // Nothing listens on the discard port of the loopback address, and the shell never gets that far. If it did,
        // it is killed and reaped at the test's time limit, so the test leaves nothing running.
        let shell = try ChildProcess("/bin/sh", ["-c", Self.script(url: "http://127.0.0.1:9/")])
        defer { shell.stop() }
        shell.closeInput()
        guard await shell.waitUntilExitedNotReaped() else {
            Issue.record("the shell went on after its input closed")
            return
        }
        #expect(shell.exitStatus() == 1)
    }

    /// Prints what the run does and the columns of its rows.
    static func printHeader(seconds: Int) {
        print("scan-soak: \(seconds) s, a look every second with the fork watch, a shell running short children")
        let columns = [
            "Minute", "Allocated", "Footprint", "CPU", "Share of a core", "Table", "Exits kept", "Exits dropped",
            "Running", "Open", "Watched", "Polled", "Rounds", "Reads", "Children read", "Left to pass",
            "Notices held back", "Held back for", "Status", "Could not be read", "Sockets passed over", "Accepted",
        ]
        print("scan-soak: | " + columns.joined(separator: " | ") + " |")
    }

    /// Prints the processor time over the whole run, the busiest minute, and how often the provider was not quiet.
    static func printSummary(since first: Mark, minutes: [Minute]) {
        let used = Usage.now().cpu - first.cpu
        let elapsed = (ContinuousClock.now - first.taken).seconds
        print(String(
            format: "scan-soak: processor time %.2f s over %.0f s, %.3f%% of a core; the busiest minute %.3f%%; "
                + "not quiet at %d of %d readings",
            used, elapsed, used / max(elapsed, 1e-9) * 100, (minutes.map(\.share).max() ?? 0) * 100,
            minutes.count { $0.reading != .quiet }, minutes.count
        ))
    }

    /// Prints one minute's row, holds the table's exits to their limit, and returns what the minute found.
    static func row(
        _ minute: Int,
        provider: SamplingProvider,
        accepted: Int,
        since mark: inout Mark
    ) async -> Minute {
        let state = await provider.state
        let status = await provider.status
        let watch = status.forkWatch
        let allocated = allocated()
        let cpu = Usage.now().cpu
        let now = ContinuousClock.now
        let share = (cpu - mark.cpu) / max((now - mark.taken).seconds, 1e-9)
        let row = [
            String(format: "%d | %.1f MB | %.1f MB", minute, megabytes(allocated), megabytes(footprint())),
            String(format: "%.3f s | %.3f%%", cpu - mark.cpu, share * 100),
            "\(state.table.count) | \(state.table.exitedCount) | \(status.exitsDropped)",
            "\(state.runningProcesses.count) | \(state.openConnections.count)",
            "\(status.processesWatched) | \(status.childrenPolled)",
            "\(watch.rounds - mark.rounds) | \(watch.reads - mark.reads)",
            "\(watch.childrenRead) | \(watch.childrenLeftToPass) | \(watch.noticesHeldBack)",
            "\(Measure.milliseconds(watch.noticesHeldBackFor)) ms | \(status.reading.rawValue)",
            "\(count(status.unreadableProcesses)) | \(count(status.socketsPassedOver)) | \(accepted)",
        ]
        print("scan-soak: | " + row.joined(separator: " | ") + " |")
        #expect(state.table.exitedCount <= state.table.exitedLimit)
        mark = Mark(cpu: cpu, taken: now, rounds: watch.rounds, reads: watch.reads)
        return Minute(allocated: allocated, share: share, reading: status.reading)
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
            megabytes(settled), megabytes(largest)
        ))
        #expect(largest <= settled + margin, "memory stays flat")
    }

    /// A count for printing, or a dash when it was not counted.
    static func count(_ value: Observed<UInt32>) -> String {
        if case let .known(number) = value {
            return "\(number)"
        }
        return "-"
    }

    /// Bytes in megabytes, for printing.
    static func megabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_048_576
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
