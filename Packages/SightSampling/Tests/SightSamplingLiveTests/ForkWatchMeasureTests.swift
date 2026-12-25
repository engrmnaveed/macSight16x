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

/// What the fork watch catches: spike S7 §4.4's load through the provider. A shell the test starts stands in for an
/// agent and runs `/usr/bin/curl` 40 times against a listener of the test's own on 127.0.0.1 that holds each connection
/// 20, 100 or 300 ms, one at a time, 8, 32 or 48 at once. The provider lists the test's own processes only, with the
/// shell as its focus and a look every second, once without the fork watch and once with it. It prints, counts and
/// times only: the connections and the children it reported, how soon after its start a child was first reported,
/// the CPU the fork watch added for each fork, the fork watch's own counts (what it left to the pass, the polls its
/// budget put off), the reads the rounds made through each seam and their thread CPU time, and the watch's cost while
/// the shell idles. It runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=forkwatch swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ForkWatchMeasureTests
///
/// `SIGHT_MEASURE_SECONDS` sets each idle run (60; 0 for none), `SIGHT_MEASURE_HOLDS` and `SIGHT_MEASURE_AT_ONCE` the
/// times held and the children at once (`20,100,300` and `1,8,32,48`), and `SIGHT_MEASURE_ROUNDS=utility` puts the
/// rounds' reads on a queue like the looks', `user-initiated` on one of that quality of service, `inline` on the
/// provider's actor (`Measure.roundQueue`). The figures in docs/engineering/architecture.md §16.9 come from here.
/// Floor: 40 of 40 connections for one child at a time; with 8 and 32 at once the first run's figures are recorded as
/// the floor.
@Suite(.serialized, .tags(.live))
struct ForkWatchMeasureTests {
    static let curl = "/usr/bin/curl"

    /// What one run gave.
    struct Outcome {
        var connections = 0
        var children = 0
        var identified = 0
        var firstReadMilliseconds: [Double] = []
        var cpu: Double = 0
        var counts = ForkWatchCounts()
        var reads = ReadCounts()
        var accepted = 0
    }

    @Test(.enabled(if: Measure.asked == "forkwatch"), .timeLimit(.minutes(30)))
    func `the fork watch catches the short-lived children of its focus, and what it costs`() async throws {
        print("forkwatch: 40 children of a shell, each connecting to a listener of the test's own on 127.0.0.1")
        print("forkwatch: | Held | At once | Fork watch | Accepted | Connections seen | Children seen | Program read | "
            + "First read after start, median / 90th / max | CPU a fork |")
        for hold in Self.list("SIGHT_MEASURE_HOLDS", default: [20, 100, 300]) {
            for atOnce in Self.list("SIGHT_MEASURE_AT_ONCE", default: [1, 8, 32, 48]) {
                let without = try await Self.run(hold: hold, atOnce: atOnce, forkWatch: false)
                let with = try await Self.run(hold: hold, atOnce: atOnce, forkWatch: true)
                for (outcome, watched) in [(without, false), (with, true)] {
                    let added = watched ? (with.cpu - without.cpu) / 40 * 1000 : 0
                    print(String(
                        format: "forkwatch: | %d ms | %d | %@ | %d | %d of 40 | %d | %d | %@ | %@ |",
                        hold, atOnce, watched ? "on" : "off", outcome.accepted, outcome.connections, outcome.children,
                        outcome.identified, Self.spread(outcome.firstReadMilliseconds),
                        watched ? String(format: "%.2f ms", added) : "-"
                    ))
                }
                Self.printCounts(with.counts, reads: with.reads, hold: hold, atOnce: atOnce)
                if atOnce == 1 {
                    #expect(with.connections == 40, "the floor: every connection of a child run one at a time")
                }
            }
        }
        try await Self.limits()
        if Measure.setting("SIGHT_MEASURE_SECONDS", default: 60) > 0 {
            try await Self.idle()
        }
    }

    /// A list of whole numbers from the environment, separated by commas, or `value`.
    static func list(_ name: String, default value: [Int]) -> [Int] {
        let given = ProcessInfo.processInfo.environment[name]?.split(separator: ",").compactMap { Int($0) } ?? []
        return given.isEmpty ? value : given
    }

    /// The same load with small limits (4 polled at once, 4 watched), to show what is counted and left to the pass.
    static func limits() async throws {
        let outcome = try await run(
            hold: 100,
            atOnce: 8,
            forkWatch: true,
            state: ForkWatchState(pollLimit: 4, watchLimit: 4)
        )
        print("forkwatch: with 4 polled at once and 4 watched, 8 at once held 100 ms: \(outcome.connections) of 40 "
            + "connections seen")
        printCounts(outcome.counts, reads: outcome.reads, hold: 100, atOnce: 8)
    }

    /// The watch on an idle shell: what the provider costs with it and without it, at each interval.
    static func idle() async throws {
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 60)
        for watched in [false, true] {
            for forkWatch in [false, true] {
                let shell = try ChildProcess("/bin/sh", ["-c", "read x"])
                defer { shell.stop() }
                try await Task.sleep(for: .milliseconds(100))
                let (provider, _) = try await start(shell: shell, watched: watched, forkWatch: forkWatch, state: nil)
                let before = Usage.now()
                try await Task.sleep(for: .seconds(seconds))
                let after = Usage.now()
                await provider.switchOff()
                let looks = await provider.looksCompleted
                print(String(
                    format: "forkwatch: idle, a look every %d s, fork watch %@: %.3f ms of CPU a second (%.4f%% of a "
                        + "core), %.2f interrupt wakeups a second, %d looks",
                    watched ? 1 : 5, forkWatch ? "on" : "off",
                    (after.cpu - before.cpu) / Double(seconds) * 1000, (after.cpu - before.cpu) / Double(seconds) * 100,
                    Double(after.interruptWakeups - before.interruptWakeups) / Double(seconds), looks
                ))
            }
        }
    }

    /// The provider, turned on over the test's own processes with the shell as its focus, once it has looked and, with
    /// the fork watch, watches the shell. Its events go to `collector` from the start.
    static func start(
        shell: ChildProcess,
        watched: Bool,
        forkWatch: Bool,
        state: ForkWatchState?,
        collector: Collector? = nil,
        tally: ReadTally = ReadTally()
    ) async throws -> (SamplingProvider, ProcessKey) {
        let tree = OwnTree(descendantsToo: true)
        tree.add(shell.pid)
        guard let shellKey = try? LiveProcessReader(personUserID: LiveProcessReader.currentUserID)
            .readProcess(shell.pid).facts.get().key
        else { throw Loopback.Failure.call("read the shell", 0) }
        let provider = SamplingProvider(
            configuration: SamplingConfiguration(
                personUserID: LiveProcessReader.currentUserID,
                connectionIDBase: UUID()
            ),
            processes: CountedProcesses(base: OwnTreeReader(tree), tally: tally),
            sockets: CountedSockets(base: LiveSocketReader(), tally: tally),
            signing: SigningQueue(reader: LiveSigningReader()),
            queue: SerialReadQueue(),
            clock: LiveSamplingClock(),
            forkWatch: forkWatch
                ? CountedWatch(base: LiveForkWatch(personUserID: LiveProcessReader.currentUserID), tally: tally)
                : NoForkWatch(),
            forkWatchState: state ?? ForkWatchState(),
            roundQueue: MarkedQueue(base: Measure.roundQueue, tally: tally)
        )
        await provider.setProcessAttention(Attention(isWatched: watched, focus: [shellKey]))
        collector?.follow(provider)
        await provider.switchOn()
        while await provider.looksCompleted < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        while forkWatch, await provider.forkWatchCounts.rounds < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        return (provider, shellKey)
    }

    /// One run: 40 children of the shell, `atOnce` at a time, each held `hold` ms by the listener.
    static func run(hold: Int, atOnce: Int, forkWatch: Bool, state: ForkWatchState? = nil) async throws -> Outcome {
        let listener = try HoldingListener(hold: .milliseconds(hold))
        defer { listener.stop() }
        let url = "http://127.0.0.1:\(listener.port)/"
        let script = "read x; i=0; while [ $i -lt 40 ]; do j=0; while [ $j -lt \(atOnce) ] && [ $((i + j)) -lt 40 ]; "
            + "do \(curl) -q -s -o /dev/null -m 5 \(url) & j=$((j + 1)); done; wait; i=$((i + j)); done; read y"
        let shell = try ChildProcess("/bin/sh", ["-c", script])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        let collector = Collector(remote: Endpoint(address: .ipv4(127, 0, 0, 1), port: listener.port))
        let tally = ReadTally()
        let (provider, shellKey) = try await start(
            shell: shell,
            watched: true,
            forkWatch: forkWatch,
            state: state,
            collector: collector,
            tally: tally
        )
        tally.reset()
        let before = Usage.now()
        shell.send("go")
        let deadline = ContinuousClock.now + .seconds(60)
        while listener.accepted < 40, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        // Let the last children end, and a look or two pass.
        try await Task.sleep(for: .milliseconds(hold + 2500))
        let after = Usage.now()
        var outcome = collector.outcome(parent: shellKey)
        outcome.cpu = after.cpu - before.cpu
        outcome.counts = await provider.forkWatchCounts
        outcome.reads = tally.counts
        outcome.accepted = listener.accepted
        await provider.switchOff()
        collector.stop()
        return outcome
    }

    /// Prints the fork watch's counts after a run.
    static func printCounts(_ counts: ForkWatchCounts, reads: ReadCounts, hold: Int, atOnce: Int) {
        print("forkwatch: counts, \(hold) ms, \(atOnce) at once: \(counts.rounds) rounds, \(counts.polls) polls, "
            + "\(reads.processReads) process reads (\(reads.gone) gone), \(reads.listings) listings, "
            + "\(reads.socketReads) socket reads, \(reads.watchStarts) watch starts, "
            + "\(counts.childrenRead) children read, "
            + "\(counts.childrenLeftToPass) left to the pass over the poll limit, "
            + "\(counts.watchesLeftToPass) not watched over the watch limit, "
            + "\(counts.pollsEnded) polled a whole second, "
            + "\(counts.watchFailures) watches that failed, \(counts.noticesDropped) notices dropped, "
            + "\(counts.pollsPutOff) polls put off for want of budget and \(counts.pollsLate) late, "
            + "notices held back for want of budget \(counts.noticesHeldBack) times for "
            + "\(Measure.milliseconds(counts.noticesHeldBackFor)) ms; \(reads.timings)")
    }

    /// The median, the 90th percentile and the largest of some times, in milliseconds.
    static func spread(_ values: [Double]) -> String {
        guard !values.isEmpty else { return "-" }
        let sorted = values.sorted()
        let percentile = { (share: Double) in sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))] }
        return String(format: "%.1f / %.1f / %.1f ms", percentile(0.5), percentile(0.9), sorted[sorted.count - 1])
    }
}

/// Follows both of a provider's streams and keeps what a run counts: the connections to one endpoint, and the children
/// of one process with whether one was ever read running one program. It compares observed text only for equality,
/// and keeps none of it.
final class Collector: Sendable {
    /// One process seen: when first, the parent it named, and whether it was ever read running `curl`.
    private struct Seen {
        var first: Date
        var parent: Observed<ProcessKey>
        var ranCurl: Bool
    }

    private struct State {
        var connections: Set<ConnectionID> = []
        var processes: [ProcessKey: Seen] = [:]
        var tasks: [Task<Void, Never>] = []
    }

    private let remote: Endpoint
    private let state = Mutex(State())

    init(remote: Endpoint) {
        self.remote = remote
    }

    /// Starts following both streams of the provider.
    func follow(_ provider: SamplingProvider) {
        let connections: AsyncStream<ConnectionEvent> = provider.events()
        let processes: AsyncStream<ProcessEvent> = provider.events()
        let remote = remote
        let following = [
            Task { [self] in
                for await event in connections {
                    if case let .appeared(connection) = event, connection.remote == .known(remote) {
                        state.withLock { _ = $0.connections.insert(connection.id) }
                    }
                }
            },
            Task { [self] in
                for await event in processes {
                    switch event {
                    case let .appeared(process), let .changed(process), let .exited(process):
                        note(process)
                    case .gap, .resynchronized, .firstPassEnded:
                        break
                    }
                }
            },
        ]
        state.withLock { $0.tasks += following }
    }

    private func note(_ process: ObservedProcess) {
        var ranCurl = false
        if case let .known(path) = process.executablePath {
            ranCurl = path.untrusted == ForkWatchMeasureTests.curl
        }
        state.withLock { state in
            if var known = state.processes[process.key] {
                known.ranCurl = known.ranCurl || ranCurl
                state.processes[process.key] = known
            } else {
                state.processes[process.key] = Seen(first: process.firstSeen, parent: process.parent, ranCurl: ranCurl)
            }
        }
    }

    /// Stops following.
    func stop() {
        state.withLock { $0.tasks }.forEach { $0.cancel() }
    }

    /// What was counted, for the children of `parent`.
    func outcome(parent: ProcessKey) -> ForkWatchMeasureTests.Outcome {
        state.withLock { state in
            var outcome = ForkWatchMeasureTests.Outcome()
            outcome.connections = state.connections.count
            let children = state.processes.filter { $0.value.parent == .known(parent) }
            outcome.children = children.count
            outcome.identified = children.count { $0.value.ranCurl }
            outcome.firstReadMilliseconds = children.map { key, value in
                (value.first.timeIntervalSince1970 * 1e6 - Double(key.startMicroseconds)) / 1000
            }
            return outcome
        }
    }
}
