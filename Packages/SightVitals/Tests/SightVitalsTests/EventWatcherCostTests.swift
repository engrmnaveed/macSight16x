// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import Foundation
import Network
@testable import SightVitals
import Synchronization
import Testing

/// Measures what the event watchers of M1-21 cost while nothing changes: the CPU time and wakeups of this test
/// process with nothing running, with the network path monitor, with a DiskArbitration session, and with both, and
/// how many callbacks each gives when it starts and while the Mac is left alone. The monitor and the session are the
/// system's own, each with the handler its watcher runs and a count added; they observe and change nothing. It is
/// the only test that runs either, and it takes minutes, so it runs only when asked for:
///
///     SIGHT_MEASURE=events swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter EventWatcherCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (60 by default). Mount, eject or change nothing while it runs.
/// It prints counts and times only; the figures in docs/engineering/architecture.md §6.5 come from it.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "events"))
struct EventWatcherCostTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 60
    }

    /// How long a watcher is left to give its callbacks at start before the measured run begins.
    static let settle: Duration = .seconds(5)

    struct Result {
        let usage: CostRun.Result
        let atStart: Int
        let span: (first: Duration, last: Duration)?
        let whileIdle: Int

        func row(_ label: String) -> String {
            let span = span.map { String(format: "%.1f to %.1f ms", $0.first.milliseconds, $0.last.milliseconds) }
            return String(
                format: "| %@ | %.4f%% | %.2f | %d | %@ | %d |",
                label,
                usage.coreShare * 100,
                Double(usage.interruptWakeups) / usage.wallSeconds,
                atStart,
                span ?? "—",
                whileIdle
            )
        }
    }

    /// Requests on a line nobody takes from, so a handler does all its work and nothing reads.
    static func requests(of source: MetricSourceID) -> WatcherRequests {
        let requests = WatcherRequests()
        requests.connect(SourceRequests(of: source, on: SourceRequestLine()))
        return requests
    }

    /// The path monitor as `NetworkPathWatcher` runs it, with its handler and a count.
    static func startPathMonitor(_ calls: WatcherCallbacks) -> @Sendable () -> Void {
        let monitor = NWPathMonitor()
        let latest = NetworkPathWatcher.Latest()
        let requests = Self.requests(of: NetworkMetrics.source)
        monitor.pathUpdateHandler = { path in
            calls.record()
            NetworkPathWatcher.handle(NetworkPathState(path), latest: latest, requests: requests)
        }
        monitor.start(queue: DispatchQueue(label: "measure.network-path"))
        return { monitor.cancel() }
    }

    /// A DiskArbitration session as `VolumeWatcher` runs it, with its handler and a count.
    static func startVolumeEvents(_ calls: WatcherCallbacks) -> @Sendable () -> Void {
        let requests = Self.requests(of: DiskSpaceMetrics.source)
        return VolumeEvents.system.watch {
            calls.record()
            VolumeWatcher.handle(requests)
        }
    }

    /// This process's usage while the watchers `start` starts are left alone, after `settle`, and their callbacks.
    static func measure(_ start: (WatcherCallbacks) -> @Sendable () -> Void) async throws -> Result {
        let calls = WatcherCallbacks()
        let began = ContinuousClock.now
        let stop = start(calls)
        try await Task.sleep(for: settle)
        let atStart = calls.count
        let span = calls.span(since: began)
        let usage = try await CostRun.measure(seconds: seconds)
        let whileIdle = calls.count - atStart
        stop()
        return Result(usage: usage, atStart: atStart, span: span, whileIdle: whileIdle)
    }

    @Test func `a watcher left alone costs nothing that can be measured`() async throws {
        let nothing = try await Self.measure { _ in {} }
        let path = try await Self.measure(Self.startPathMonitor)
        let volumes = try await Self.measure(Self.startVolumeEvents)
        let both = try await Self.measure { calls in
            let stopPath = Self.startPathMonitor(calls)
            let stopVolumes = Self.startVolumeEvents(calls)
            return {
                stopPath()
                stopVolumes()
            }
        }

        print("Event watchers left alone: \(Self.seconds) s per run after \(Self.settle) to settle, this process only")
        print("| Run | Share of one core | Interrupt wakeups per second | Callbacks at start"
            + " | First and last, from start | Callbacks while left alone |")
        print("|---|---|---|---|---|---|")
        print(nothing.row("Nothing"))
        print(path.row("Path monitor"))
        print(volumes.row("DiskArbitration session"))
        print(both.row("Both"))

        // What a stopped watch leaves for the rest of the process: its emptied context.
        let context = VolumeEventsSession.Context {}
        context.empty()
        print("A stopped watch's context: \(malloc_size(Unmanaged.passUnretained(context).toOpaque())) bytes")
    }

    @Test func `path watchers made and let go are gone, and with them their monitors`() {
        var released: [() -> Bool] = []
        for _ in 0 ..< 20 {
            let watcher = NetworkPathWatcher()
            weak let gone = watcher
            released.append { gone == nil }
        }
        #expect(released.allSatisfy { $0() })
    }
}

/// Counts a watcher's callbacks, and keeps when the first and the last came.
final class WatcherCallbacks: Sendable {
    private struct State {
        var count = 0
        var first: ContinuousClock.Instant?
        var last: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    func record() {
        let now = ContinuousClock.now
        state.withLock { state in
            state.count += 1
            state.first = state.first ?? now
            state.last = now
        }
    }

    var count: Int {
        state.withLock { $0.count }
    }

    /// When the first and the last callback came, counted from `start`.
    func span(since start: ContinuousClock.Instant) -> (first: Duration, last: Duration)? {
        state.withLock { state in
            guard let first = state.first, let last = state.last else { return nil }
            return (start.duration(to: first), start.duration(to: last))
        }
    }
}

private extension Duration {
    var milliseconds: Double {
        self / .milliseconds(1)
    }
}
