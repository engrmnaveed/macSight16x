// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// A shell's children as the system lists them: those running, and those that have exited but that the shell has not
/// reaped yet, which are still listed and read gone. Counts every read of one process.
final class ReapingShell: ProcessReader {
    private struct State {
        var running: [ProcessFacts]
        var exited: Set<Int32>
        var reads: [Int32: Int] = [:]
    }

    let shell: ProcessKey
    private let state: Mutex<State>

    init(shell: ProcessKey, running: [ProcessFacts] = [], exited: Set<Int32> = []) {
        self.shell = shell
        state = Mutex(State(running: running, exited: exited))
    }

    /// How many times one process was read, of every pid.
    var reads: Int {
        state.withLock { $0.reads.values.reduce(0, +) }
    }

    /// How many times these pids were read.
    func reads(of pids: Set<Int32>) -> Int {
        state.withLock { state in pids.reduce(0) { $0 + (state.reads[$1] ?? 0) } }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        Fixture.list([Fixture.facts(shell)] + state.withLock(\.running))
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        state.withLock { state in
            state.reads[pid, default: 0] += 1
            let found = ([Fixture.facts(shell)] + state.running).first { $0.key.pid == pid }
            return ProcessReading(pid: pid, facts: found.map { .success($0) } ?? .failure(.gone))
        }
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        state.withLock { state in
            guard process == shell else { return .success([]) }
            return .success(state.running.map(\.key.pid) + state.exited.sorted())
        }
    }
}

/// What the fork watch costs when its focus starts children in bulk, as counts that fail if a cost that grows without
/// limit comes back.
struct ForkWatchCostTests {
    static let shell = Fixture.key(10)
    static let focus = Attention(isWatched: true, focus: [shell])

    @Test func `a child that has exited but is not yet reaped is read once, not at every fork, until the next look`() {
        let exited = Set<Int32>(1000 ..< 1500)
        let reader = ReapingShell(shell: Self.shell, exited: exited)
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = CoreDriver()
        driver.core.setProcessAttention(Self.focus, at: .zero)
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        driver.round(at: 0.01, processes: reader, watch: watch)
        // The shell forks again and again; its exited children stay listed until it reaps them.
        for step in 1 ... 40 {
            driver.round(
                at: 0.01 + Double(step) / 1000,
                processes: reader,
                watch: watch,
                notices: [.forked(Self.shell)]
            )
        }
        #expect(reader.reads(of: exited) == exited.count)
        #expect(driver.core.forkWatch.counts.childrenGone == UInt64(exited.count))
        // The next look has read what the watch left: a fork after it reads each of them once more.
        driver.look(at: 1, [Fixture.facts(Self.shell)])
        driver.round(at: 1.01, processes: reader, watch: watch, notices: [.forked(Self.shell)])
        driver.round(at: 1.02, processes: reader, watch: watch, notices: [.forked(Self.shell)])
        #expect(reader.reads(of: exited) == 2 * exited.count)
    }

    /// A core with 1,000 running processes and a polled child, after 3,000 processes appeared and exited over twelve
    /// looks; with `lagging`, one process subscriber took its opening and stopped, so its buffer holds every exit.
    static func busyCore(lagging: Bool) -> BusyCore {
        let child = Fixture.key(11, started: 2)
        let watch = ScriptedForkWatch(alive: [shell, child])
        var driver = CoreDriver()
        driver.core.setProcessAttention(focus, at: .zero)
        let others = (0 ..< 1000).map { Fixture.facts(Fixture.key(Int32(1000 + $0), started: 5)) }
        driver.look(at: 0, [Fixture.facts(shell)] + others)
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        if !lagging {
            driver.core.unsubscribe(1)
        }
        var next: Int32 = 5000
        var time = 1.0
        for _ in 0 ..< 6 {
            let batch = (0 ..< 500).map { _ -> ProcessFacts in
                next += 1
                return Fixture.facts(Fixture.key(next, started: 6))
            }
            driver.look(at: time, [Fixture.facts(shell)] + others + batch)
            driver.look(at: time + 1, [Fixture.facts(shell)] + others)
            time += 2
        }
        let world = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell), Fixture.facts(child, parent: shell)]))
        driver.round(at: time, processes: world, watch: watch, notices: [.forked(shell)])
        return BusyCore(driver: driver, world: world, watch: watch, time: time)
    }

    /// A core after `busyCore(lagging:)`, with the world its child lives in, its watch, and the time it stands at.
    struct BusyCore {
        var driver: CoreDriver
        var world: ScriptedProcesses
        var watch: ScriptedForkWatch
        var time: Double
    }

    /// Runs `rounds` rounds of `busy` that each read the polled child again, and gives the processor time this thread
    /// spent on them, in seconds: the rounds find nothing new, or, with `changing`, a new program each time, a process
    /// event. Processor time, not the wall clock: on a busy machine the rounds also wait for a processor, which the
    /// wall clock counts and this does not (M0-23).
    static func pollRounds(_ rounds: Int, of busy: inout BusyCore, changing: Bool) -> Double {
        let child = Fixture.key(11, started: 2)
        let worlds = (0 ..< 2).map { step in
            ScriptedProcesses(list: Fixture.list([
                Fixture.facts(shell),
                Fixture.facts(child, parent: shell, program: "example-\(step)"),
            ]))
        }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        for index in 0 ..< rounds {
            busy.time += 0.002
            let read = changing ? worlds[index % 2] : busy.world
            busy.driver.round(at: busy.time, processes: read, watch: busy.watch, notices: [.execed(child)])
        }
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
    }

    /// The cheapest of five runs of `rounds` rounds each, on a core whose subscriber keeps up and on one whose
    /// subscriber lags, in seconds. The two take turns, so a busy moment slows runs of both, and the cheapest run of
    /// each is one that was not slowed.
    static func pollCosts(_ rounds: Int, changing: Bool = false) -> (keepingUp: Double, lagging: Double) {
        var keepingUpCore = busyCore(lagging: false)
        var laggingCore = busyCore(lagging: true)
        var keepingUp = Double.infinity
        var lagging = Double.infinity
        for run in 0 ..< 5 {
            // Each goes first in turn.
            if run.isMultiple(of: 2) {
                keepingUp = min(keepingUp, pollRounds(rounds, of: &keepingUpCore, changing: changing))
                lagging = min(lagging, pollRounds(rounds, of: &laggingCore, changing: changing))
            } else {
                lagging = min(lagging, pollRounds(rounds, of: &laggingCore, changing: changing))
                keepingUp = min(keepingUp, pollRounds(rounds, of: &keepingUpCore, changing: changing))
            }
        }
        return (keepingUp, lagging)
    }

    @Test func `a round that reads a child again and finds nothing new costs the same with a subscriber that lags`() {
        let rounds = 500
        let (keepingUp, lagging) = Self.pollCosts(rounds)
        // Before the ends held were kept as they change, the subscriber's 3,000 exits made each such round some 400
        // times dearer; a round with no process event now reads neither the buffers nor the table.
        #expect(keepingUp > 0, "the rounds ran on this thread, where their processor time is counted")
        #expect(lagging < keepingUp * 4 + 0.002, "keeping up \(keepingUp) s, lagging \(lagging) s for \(rounds) rounds")
    }

    @Test func `a round with a process event costs the same with a subscriber that lags: it only adds to the table`() {
        let rounds = 500
        let (keepingUp, lagging) = Self.pollCosts(rounds, changing: true)
        // A round that held again everything the last look held, the subscriber's 3,000 exits among them, cost in
        // proportion to them.
        #expect(keepingUp > 0, "the rounds ran on this thread, where their processor time is counted")
        #expect(lagging < keepingUp * 4 + 0.002, "keeping up \(keepingUp) s, lagging \(lagging) s for \(rounds) rounds")
    }

    @Test func `a subscriber's ends held follow its events as they are appended, delivered and dropped`() {
        let first = Fixture.key(20)
        let second = Fixture.key(21, started: 2)
        var running = ObservedProcess.sample(first)
        var buffer = SubscriberBuffer<ProcessEvent>(opening: [.resynchronized], start: Fixture.at(0), limit: 6)
        #expect(buffer.endsHeld.isEmpty)
        running.lastSeen = Fixture.at(1)
        var ended = running
        ended.exit = ProcessExit(time: Fixture.at(2), isExact: false)
        buffer.append([.appeared(running), .appeared(.sample(second)), .exited(ended)])
        #expect(buffer.endsHeld == [first])
        let order: ([ProcessEvent]) -> [ProcessEvent] = { $0 }
        while buffer.next(moment: Fixture.at(2), openNow: { [] }, order: order) != nil {}
        #expect(buffer.endsHeld.isEmpty)
        // Falling behind keeps only the final records of what the subscriber holds open.
        var gone = ObservedProcess.sample(second)
        gone.exit = ProcessExit(time: Fixture.at(3), isExact: false)
        buffer.append(Array(repeating: .changed(.sample(second)), count: 6) + [.exited(gone)])
        #expect(buffer.isBehind)
        #expect(buffer.endsHeld == [second])
    }
}

extension ObservedProcess {
    /// A running record of one of the person's processes, first seen at the first look.
    static func sample(_ key: ProcessKey) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .sampling,
            parent: .known(Fixture.launchd),
            ownerUserID: .known(Fixture.person),
            executablePath: Fixture.path("example-tool"),
            name: .known(ObservedString("example-tool")),
            signing: .unknown(.notReported),
            workingDirectory: .known(ObservedString("/Volumes/Projects/example")),
            responsible: .unknown(.notCovered),
            firstSeen: Fixture.at(0),
            lastSeen: Fixture.at(0),
            exit: nil
        )
    }
}
