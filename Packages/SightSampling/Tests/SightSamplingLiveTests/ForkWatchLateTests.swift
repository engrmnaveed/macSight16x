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

/// Whether the fork watch sees the connections that a program opens once it is read every 20 ms only (`ForkPolling`).
/// S7's load (`ForkWatchMeasureTests`) does not say: its programs connect as they start, while they are read every
/// 10 ms. Here a shell the test starts runs 150 programs, one at a time, each of which waits 200 ms and then connects
/// to a listener of the test's own on 127.0.0.1, which holds the connection 20, 22 or 25 ms and notes for how long it
/// held it in fact. The budget is lifted, so that the time between two reads alone decides, and the looks come every
/// five seconds. It prints counts and times only, and runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=forkwatch-late swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ForkWatchLateTests
///
/// `SIGHT_MEASURE_HOLDS` sets the times held (`20,22,25`), `SIGHT_MEASURE_CHILDREN` how many programs (150).
/// Floor, for a quiet Mac: every connection held for longer than two reads on time can be apart is seen.
@Suite(.serialized, .tags(.live))
struct ForkWatchLateTests {
    /// What one run gave.
    struct Outcome {
        /// How long each connection was held, shortest first.
        var held: [Duration] = []
        /// How long each of those that no read saw was held.
        var missed: [Duration] = []
        var counts = ForkWatchCounts()
    }

    @Test(.enabled(if: Measure.asked == "forkwatch-late"), .timeLimit(.minutes(30)))
    func `the fork watch sees a connection opened after 200 ms and held for longer than its reads are apart`(
    ) async throws {
        let apart = ForkPolling.slowInterval + SamplingProvider.pollLeeway
        let children = Measure.setting("SIGHT_MEASURE_CHILDREN", default: 150)
        print("forkwatch-late: \(children) children of a shell, each connecting 200 ms after it started")
        print("forkwatch-late: | Held | Held in fact, shortest / median / longest | Seen | Missed, held in fact "
            + "| Reads 10 ms late or more | Load average, before and after |")
        for hold in ForkWatchMeasureTests.list("SIGHT_MEASURE_HOLDS", default: [20, 22, 25]) {
            let before = Self.load
            let outcome = try await Self.run(hold: hold, children: children)
            let held = outcome.held.map { $0 / .milliseconds(1) }
            let missed = outcome.missed.map { String(format: "%.2f", $0 / .milliseconds(1)) }
            print(String(
                format: "forkwatch-late: | %d ms | %.2f / %.2f / %.2f ms | %d of %d | %@ | %llu of %llu "
                    + "| %.1f, %.1f |",
                hold, held.first ?? 0, held.isEmpty ? 0 : held[held.count / 2], held.last ?? 0,
                held.count - missed.count, held.count, missed.isEmpty ? "-" : missed.joined(separator: " "),
                outcome.counts.pollsLate, outcome.counts.polls, before, Self.load
            ))
            #expect(held.count == children, "every program connected")
            #expect(
                outcome.missed.allSatisfy { $0 <= apart },
                "the floor, on a quiet Mac: every connection held for longer than two reads on time can be apart"
            )
        }
    }

    /// The Mac's load average over the last minute.
    static var load: Double {
        var averages = [0.0]
        return getloadavg(&averages, 1) == 1 ? averages[0] : -1
    }

    /// One run: the shell's children, one at a time. Each is one process from its start to its end: it waits, then
    /// becomes the `curl` that connects.
    static func run(hold: Int, children: Int) async throws -> Outcome {
        let listener = try HoldingListener(hold: .milliseconds(hold), notesTimes: true)
        defer { listener.stop() }
        let command = "/bin/sh -c '/bin/sleep 0.2; exec \(ForkWatchMeasureTests.curl) -q -s -o /dev/null -m 5 "
            + "http://127.0.0.1:\(listener.port)/'"
        let script = "echo ready; read x; i=0; while [ $i -lt \(children) ]; do \(command); i=$((i + 1)); done; "
            + "echo done; read y"
        let shell = try ChildProcess("/bin/sh", ["-c", script], keepingOutput: true)
        defer { shell.stop() }
        try await shell.waitForLine("ready", "the shell is ready")
        let (provider, _) = try await ForkWatchMeasureTests.start(
            shell: shell,
            watched: false,
            forkWatch: true,
            state: ForkWatchState(budget: .unlimited)
        )
        let remote = Endpoint(address: .ipv4(127, 0, 0, 1), port: listener.port)
        let ports = Mutex<Set<UInt16>>([])
        try await withThrowingTaskGroup(of: Void.self) { group in
            let events: AsyncStream<ConnectionEvent> = provider.events()
            group.addTask {
                for await event in events {
                    if case let .appeared(connection) = event, connection.remote == .known(remote),
                       case let .known(local) = connection.local
                    {
                        ports.withLock { _ = $0.insert(local.port) }
                    }
                }
            }
            shell.send("go")
            try await shell.waitForLine("done", "the shell ran its children")
            // The last connection's round has ended, and its events are taken.
            try await Task.sleep(for: .milliseconds(300))
            group.cancelAll()
        }
        var outcome = Outcome()
        outcome.counts = await provider.forkWatchCounts
        await provider.switchOff()
        let seen = ports.withLock(\.self)
        outcome.held = listener.times.values.sorted()
        outcome.missed = listener.times.filter { !seen.contains($0.key) }.values.sorted()
        return outcome
    }
}
