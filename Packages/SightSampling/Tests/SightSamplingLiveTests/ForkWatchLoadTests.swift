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

/// What the fork watch costs when its focus starts children in bulk: a shell the test starts runs `/usr/bin/true` or
/// `/bin/sleep` by the hundred or the thousand, at once, one at a time, or without end, while the provider looks every
/// second over the test's own processes with the shell as its focus. Each load runs once without the fork watch and
/// once with it. It prints counts and times only: the CPU the fork watch added (with less without), the rounds, the
/// reads the rounds made through each seam, the children the stream reported and how soon after its start each was
/// first reported, what was left to the pass, and, for the loads that run without end, the CPU added in the worst
/// second and the worst ten seconds. It runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=forkwatch-load swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ForkWatchLoadTests
///
/// `SIGHT_MEASURE_RUNS` sets how many times each load runs (3), `SIGHT_MEASURE_LOADS` which loads (by number, from 1,
/// separated by commas; all but the last by default). The figures in docs/engineering/architecture.md §16.9 come from
/// here.
///
/// The last load, 8, is an agent's ordinary work and not a flood: `traffic-lab pace`'s, two commands a second, each a
/// `curl` whose connection a listener of the test's own on 127.0.0.1 holds 180 ms. It takes ten minutes without the
/// watch and ten with it (`SIGHT_MEASURE_SECONDS`, 600), so it runs only when named, and it alone has bounds, for a
/// quiet Mac: the watch adds at most 1% of a core over the whole run, 2% in the worst ten seconds and 10% in the worst
/// second.
@Suite(.serialized, .tags(.live))
struct ForkWatchLoadTests {
    /// One load: what the shell runs once told to go, and whether it runs long enough to judge the worst ten seconds.
    struct Load {
        var name: String
        var script: String
        var isEndless = false
        /// Whether the test hands the shell its commands while it runs, at a steady pace.
        var isPaced = false
    }

    /// The time between two commands of the paced load, and how long the connection of each is held.
    static let apart: Duration = .milliseconds(500)
    static let hold: Duration = .milliseconds(180)

    static let loads: [Load] = [
        Load(
            name: "1,000 short children at once",
            script: "i=0; while [ $i -lt 1000 ]; do /usr/bin/true & i=$((i+1)); done; wait"
        ),
        Load(
            name: "1,000 short children one at a time",
            script: "i=0; while [ $i -lt 1000 ]; do /usr/bin/true; i=$((i+1)); done"
        ),
        Load(
            name: "200 children living 2 s, at once",
            script: "i=0; while [ $i -lt 200 ]; do /bin/sleep 2 & i=$((i+1)); done; wait"
        ),
        Load(
            name: "200 times a child living 1.5 s and one living 20 ms",
            script: "i=0; while [ $i -lt 200 ]; do /bin/sleep 1.5 & /bin/sleep 0.02; i=$((i+1)); done; wait"
        ),
        Load(
            name: "without end, 20 s: a child living 1.5 s and one living 20 ms, again and again",
            script: "i=0; while [ $i -lt 650 ]; do /bin/sleep 1.5 & /bin/sleep 0.02; i=$((i+1)); done; wait",
            isEndless: true
        ),
        Load(
            name: "without end, 20 s: 200 short children at once, again and again",
            script: "j=0; while [ $j -lt 100 ]; do i=0; while [ $i -lt 200 ]; do /usr/bin/true & i=$((i+1)); done; "
                + "wait; /bin/sleep 0.1; j=$((j+1)); done",
            isEndless: true
        ),
        Load(
            name: "without end, 20 s: short children one at a time",
            script: "i=0; while [ $i -lt 12000 ]; do /usr/bin/true; i=$((i+1)); done",
            isEndless: true
        ),
        Load(
            name: "pace: two commands a second, each connection held 180 ms",
            script: "while read -r url; do \(ForkWatchMeasureTests.curl) -q -s -o /dev/null -m 20 \"$url\" </dev/null; "
                + "done",
            isEndless: true,
            isPaced: true
        ),
    ]

    /// What one run gave.
    struct Outcome {
        var cpu: Double = 0
        var wall: Double = 0
        var perSecond: [Double] = []
        var counts = ForkWatchCounts()
        var reads = ReadCounts()
        var events = 0
        var children = 0
        var firstReadMilliseconds: [Double] = []
        var loadAverage: Double = 0
    }

    @Test(.enabled(if: Measure.asked == "forkwatch-load"), .timeLimit(.minutes(90)))
    func `what the fork watch costs when its focus starts children in bulk`() async throws {
        let runs = Measure.setting("SIGHT_MEASURE_RUNS", default: 3)
        let floods = Self.loads.indices.filter { !Self.loads[$0].isPaced }.map { $0 + 1 }
        let chosen = ForkWatchMeasureTests.list("SIGHT_MEASURE_LOADS", default: floods)
        for number in chosen where Self.loads.indices.contains(number - 1) {
            let load = Self.loads[number - 1]
            for run in 1 ... runs {
                let without = try await Self.run(load, forkWatch: false)
                let with = try await Self.run(load, forkWatch: true)
                Self.report(load, number: number, run: run, without: without, with: with)
            }
        }
    }

    /// Prints one run of one load, with the fork watch less without it.
    static func report(_ load: Load, number: Int, run: Int, without: Outcome, with: Outcome) {
        let added = with.cpu - without.cpu
        let counts = with.counts
        print(String(
            format: "forkwatch-load: %d. %@, run %d | CPU added %.3f s (%.2f%% of a core over %.1f s) | rounds %llu "
                + "| polls %llu | process reads %d (%d gone) | listings %d | socket reads %d | watch starts %d "
                + "| children read %llu | children seen %d of the shell's | left to the pass %llu | first read %@",
            number, load.name, run, added, added / max(with.wall, 0.001) * 100, with.wall, counts.rounds, counts.polls,
            with.reads.processReads, with.reads.gone, with.reads.listings, with.reads.socketReads,
            with.reads.watchStarts, counts.childrenRead, with.children, counts.childrenLeftToPass,
            ForkWatchMeasureTests.spread(with.firstReadMilliseconds)
        ))
        print(String(
            format: "forkwatch-load: %d, run %d: %llu reads charged, %llu polls put off and %llu late, %llu children "
                + "gone when first read, notices held back for want of budget %llu times for %lld ms, %d events "
                + "handled by the watch; %@",
            number, run, counts.reads, counts.pollsPutOff, counts.pollsLate, counts.childrenGone,
            counts.noticesHeldBack, Measure.milliseconds(counts.noticesHeldBackFor), with.events, with.reads.timings
        ))
        guard load.isEndless else { return }
        let seconds = min(with.perSecond.count, without.perSecond.count)
        let difference = (0 ..< seconds).map { with.perSecond[$0] - without.perSecond[$0] }
        let worstSecond = difference.max() ?? 0
        let worstTen = (0 ... max(0, seconds - 10)).map { start in
            difference[start ..< min(seconds, start + 10)].reduce(0, +) / 10
        }.max() ?? 0
        print(String(
            format: "forkwatch-load: %d, run %d: added in the worst second %.1f%% of a core, in the worst ten seconds "
                + "%.2f%% (over %d seconds); the load average at the end %.1f without the watch, %.1f with it",
            number, run, worstSecond * 100, worstTen * 100, seconds, without.loadAverage, with.loadAverage
        ))
        guard load.isPaced else { return }
        #expect(added / max(with.wall, 0.001) <= 0.01, "the bound, on a quiet Mac: 1% of a core over the whole run")
        #expect(worstTen <= 0.02, "the bound, on a quiet Mac: 2% of a core in the worst ten seconds")
        #expect(worstSecond <= 0.1, "the bound, on a quiet Mac: 10% of a core in the worst second")
    }

    /// One run of a load: the provider over the shell, the shell told to go, and the CPU sampled each second until it
    /// has finished and the last children have been polled.
    static func run(_ load: Load, forkWatch: Bool) async throws -> Outcome {
        let shell = try ChildProcess("/bin/sh", ["-c", "read x; " + load.script + "; read y"])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        let listener = load.isPaced ? try HoldingListener(hold: hold) : nil
        defer { listener?.stop() }
        let commands = listener.map { listener in
            let count = Int(.seconds(Measure.setting("SIGHT_MEASURE_SECONDS", default: 600)) / apart)
            return (count: count, url: "http://127.0.0.1:\(listener.port)/")
        }
        let tally = ReadTally()
        let collector = Collector(remote: Endpoint(address: .ipv4(127, 0, 0, 1), port: 9))
        let (provider, shellKey) = try await start(
            shell: shell,
            forkWatch: forkWatch,
            tally: tally,
            collector: collector
        )
        tally.reset()
        let before = Usage.now()
        let started = ContinuousClock.now
        shell.send("go")
        let samples = try await sampleUntilDone(shell, from: before.cpu, started: started, handing: commands)
        let after = Usage.now()
        #expect(listener?.accepted == commands?.count, "every command connected")
        var outcome = Outcome()
        outcome.loadAverage = ForkWatchLateTests.load
        outcome.cpu = after.cpu - before.cpu
        outcome.wall = (ContinuousClock.now - started).seconds
        outcome.perSecond = samples
        outcome.counts = await provider.forkWatchCounts
        outcome.reads = tally.counts
        outcome.events = tally.events
        let seen = collector.outcome(parent: shellKey)
        outcome.children = seen.children
        outcome.firstReadMilliseconds = seen.firstReadMilliseconds
        await provider.switchOff()
        collector.stop()
        return outcome
    }

    /// The CPU the test process took in each second from `started`, until the shell has had no children for a second
    /// and a half (the last are polled up to a second after they were found), or two minutes have passed.
    ///
    /// With commands, the shell is handed so many meanwhile, one for each `apart`, and has two minutes more than they
    /// take. A turn of the loop hands one over up to 50 ms late, so they begin at every moment between two looks.
    static func sampleUntilDone(
        _ shell: ChildProcess,
        from cpu: Double,
        started: ContinuousClock.Instant,
        handing commands: (count: Int, url: String)? = nil
    ) async throws -> [Double] {
        var samples: [Double] = []
        var last = cpu
        var nextSample = started + .seconds(1)
        var idleSince: ContinuousClock.Instant?
        var handed = 0
        let count = commands?.count ?? 0
        while ContinuousClock.now < started + apart * count + .seconds(120) {
            try await Task.sleep(for: .milliseconds(50))
            if let commands, handed < count, ContinuousClock.now >= started + apart * handed {
                shell.send(commands.url)
                handed += 1
            }
            if ContinuousClock.now >= nextSample {
                let now = Usage.now().cpu
                samples.append(now - last)
                last = now
                nextSample += .seconds(1)
            }
            let busy = (try? LiveProcessCalls().childIDs(of: shell.pid).get().isEmpty == false) ?? false
            if busy {
                idleSince = nil
            } else if idleSince == nil {
                idleSince = ContinuousClock.now
            }
            if let idleSince, ContinuousClock.now - idleSince > .milliseconds(1500),
               ContinuousClock.now > started + .seconds(2)
            {
                break
            }
        }
        return samples
    }

    /// The provider over the test's own processes, the shell its focus and a look every second, once it has looked
    /// and, with the fork watch, watches the shell; its reads counted by `tally` and its events followed by
    /// `collector`.
    static func start(
        shell: ChildProcess,
        forkWatch: Bool,
        tally: ReadTally,
        collector: Collector
    ) async throws -> (SamplingProvider, ProcessKey) {
        let tree = OwnTree(descendantsToo: true)
        tree.add(shell.pid)
        guard let shellKey = try? LiveProcessReader(personUserID: LiveProcessReader.currentUserID)
            .readProcess(shell.pid).facts.get().key
        else { throw Loopback.Failure.call("read the shell", 0) }
        let watch: any ForkWatch = forkWatch
            ? CountedWatch(base: LiveForkWatch(personUserID: LiveProcessReader.currentUserID), tally: tally)
            : NoForkWatch()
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
            forkWatch: watch,
            forkWatchState: ForkWatchState(),
            roundQueue: MarkedQueue(base: Measure.roundQueue, tally: tally)
        )
        await provider.setProcessAttention(Attention(isWatched: true, focus: [shellKey]))
        collector.follow(provider)
        await provider.switchOn()
        while await provider.looksCompleted < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        while forkWatch, await provider.forkWatchCounts.rounds < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        return (provider, shellKey)
    }
}
