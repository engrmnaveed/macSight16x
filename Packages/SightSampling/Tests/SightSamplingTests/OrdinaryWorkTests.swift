// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// An agent's ordinary work must not bring the fork watch to its limit, or what Sight says of that limit would stand
/// all day and say nothing (M2-42). The bar: one shell that runs two commands a second, each 200 ms long, for ten
/// minutes, on a made-up clock, with the budget the provider runs with.
struct OrdinaryWorkTests {
    @Test(arguments: [false, true])
    func `two commands a second for ten minutes never bring the watch to its limit`(inShells: Bool) async {
        var work = OrdinaryWork(inShells: inShells)
        await work.run(for: 600)
        let watch = work.driver.core.forkWatch
        #expect(watch.limited == nil)
        // It followed all of it, and lives on what the budget gains: its burst is not what carried it through.
        #expect(watch.counts.childrenRead == (inShells ? 2400 : 1200))
        #expect(work.spent <= watch.budget.perSecond * 600, "\(work.spent / 600) reads a second")
    }

    /// The same work with a poll every 2 ms for the first 100 ms and then every 10 ms, as it was: at its limit within
    /// seconds, with every program found all the same.
    @Test(arguments: [false, true])
    func `with the steps it had before, the same work brings the watch to its limit`(inShells: Bool) async {
        var work = OrdinaryWork(inShells: inShells) { found, last in
            let next = ForkPolling.slot(after: last, step: .milliseconds(2))
            return next <= found + .milliseconds(100) ? next : ForkPolling.slot(after: last, step: .milliseconds(10))
        }
        await work.run(for: 30)
        #expect(work.driver.core.forkWatch.limited.map { $0.from < .seconds(15) } == true)
        #expect(work.driver.core.forkWatch.counts.childrenRead == (inShells ? 120 : 60))
    }
}

/// The made-up shell at its work, and the core that watches it as the provider drives it: a look every second, and a
/// round whenever one is due.
struct OrdinaryWork {
    /// One thing that happens to a process of the shell's.
    private enum Event {
        case starts(ProcessKey, parent: ProcessKey)
        case runs(ProcessKey, program: String)
        case ends(ProcessKey)
    }

    static let shell = Fixture.key(10)

    var driver = CoreDriver()
    private let inShells: Bool
    /// When a child found at one time and read at another is read next, in place of `ForkPolling`'s own steps.
    private let steps: ((_ found: Duration, _ last: Duration) -> Duration)?
    private let processes = TreeProcesses([Fixture.facts(shell)])
    private let watch = ScriptedForkWatch(alive: [shell])
    private var running = [Fixture.facts(shell)]
    private var notices: [ForkNotice] = []

    /// With `inShells`, each command runs in a shell of its own, as many agents start theirs.
    init(inShells: Bool, steps: ((_ found: Duration, _ last: Duration) -> Duration)? = nil) {
        self.inShells = inShells
        self.steps = steps
    }

    /// What the rounds have spent, in reads, their own cost included.
    var spent: Int {
        let counts = driver.core.forkWatch.counts
        return Int(counts.rounds) * driver.core.forkWatch.budget.perRound + Int(counts.reads)
    }

    /// Lets the shell work for so many seconds.
    mutating func run(for seconds: Int) async {
        driver.core.setProcessAttention(Attention(isWatched: true, focus: [Self.shell]), at: .zero)
        var now = Duration.zero
        var look = 0
        var command = 0
        var coming = Self.events(of: command, inShells: inShells)
        while now < .seconds(seconds) {
            let due = driver.core.nextWatchDue(noticesWaiting: !notices.isEmpty) ?? .seconds(look)
            now = max(now, min(due, .seconds(look), coming[0].at))
            if now == .seconds(look) {
                driver.look(at: Double(look), running)
                look += 1
                await Task.yield()
            }
            if coming[0].at <= now {
                happen(coming.removeFirst().event)
                if coming.isEmpty {
                    command += 1
                    coming = Self.events(of: command, inShells: inShells)
                }
            }
            serve(at: now)
        }
    }

    /// One command's life, 200 ms long, two of them a second. Each begins at another part of the polls' grid. A new
    /// process runs its program a millisecond after its parent forked it.
    private static func events(of command: Int, inShells: Bool) -> [(at: Duration, event: Event)] {
        let start = Duration.milliseconds(100 + 500 * command) + .microseconds(command * 1300 % 20000)
        func key(_ pid: Int) -> ProcessKey {
            ProcessKey(pid: Int32(pid), startMicroseconds: Fixture.boot + start.nanoseconds / 1000 + 2_000_000)
        }
        let tool = key(1000 + 2 * command)
        guard inShells else {
            return [
                (start, .starts(tool, parent: shell)),
                (start + .milliseconds(1), .runs(tool, program: "example-tool")),
                (start + .milliseconds(200), .ends(tool)),
            ]
        }
        let around = key(1001 + 2 * command)
        return [
            (start, .starts(around, parent: shell)),
            (start + .milliseconds(1), .runs(around, program: "example-shell")),
            (start + .milliseconds(4), .starts(tool, parent: around)),
            (start + .milliseconds(5), .runs(tool, program: "example-tool")),
            (start + .milliseconds(200), .ends(tool)),
            (start + .milliseconds(201), .ends(around)),
        ]
    }

    /// Something happens, and the watch is told.
    private mutating func happen(_ event: Event) {
        switch event {
        case let .starts(key, parent):
            running.append(Fixture.facts(key, parent: parent, program: "example-agent"))
            watch.live(key)
            notices.append(.forked(parent))
        case let .runs(key, program):
            running = running.map { process in
                process.key == key ? Fixture.facts(key, parent: process.parent.knownKey, program: program) : process
            }
            notices.append(.execed(key))
        case let .ends(key):
            running.removeAll { $0.key == key }
            notices.append(.exited(key))
        }
        processes.set(running)
    }

    /// Runs the round due, as the provider does: the notices are taken once the budget holds a round for them.
    private mutating func serve(at now: Duration) {
        if driver.core.takesNotices(at: now, waiting: !notices.isEmpty) {
            driver.core.noteForkNotices(ForkNotices(notices: notices, dropped: 0))
            notices = []
        }
        guard let plan = driver.core.beginWatchRound(at: now) else { return }
        let sockets = LimitedSockets([:])
        let read = WatchRoundReading.read(plan, processes: processes, sockets: sockets, watch: watch)
        _ = driver.core.completeWatchRound(plan, read: read, signatures: [:], endedAt: now)
        guard let steps else { return }
        for (key, poll) in driver.core.forkWatch.polled {
            driver.core.forkWatch.polled[key]?.next = steps(poll.found, now)
        }
    }
}
