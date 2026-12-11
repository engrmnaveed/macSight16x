// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightSampling
import Testing

/// How a round reads through the seams: children listed and read at once within the room, the new ones of the
/// person's watched within their focus process's room and listed again at once, the rest read again, and sockets.
struct WatchRoundReadingTests {
    static let shell = Fixture.key(10)
    static let child = Fixture.key(11, started: 2)
    static let grandchild = Fixture.key(12, started: 3)
    static let foreign = Fixture.key(13, started: 4)

    static let processes = ScriptedProcesses(list: Fixture.list([
        Fixture.facts(shell),
        Fixture.facts(child, parent: shell),
        Fixture.facts(grandchild, parent: child),
        Fixture.facts(foreign, parent: shell, owner: Fixture.other),
    ]))

    static func plan(
        parents: [ProcessKey] = [shell],
        rereads: [ProcessKey] = [],
        starts: [ProcessKey] = [],
        known: Set<Int32> = [10],
        childRoom: Int = 32,
        watchRoom: Int = 256
    ) -> WatchRoundPlan {
        var roots: [ProcessKey: ProcessKey] = [:]
        for key in parents + starts {
            roots[key] = shell
        }
        return WatchRoundPlan(
            elapsed: .seconds(1),
            parents: parents,
            rereads: rereads,
            exits: [],
            starts: starts,
            roots: roots,
            known: known,
            childRoom: childRoom,
            watchRoom: [shell: watchRoom],
            personUserID: Fixture.person,
            socketLimit: 100
        )
    }

    @Test func `a fork lists the parent's children, reads each new one, and watches and lists the person's at once`() {
        let watch = ScriptedForkWatch(alive: [Self.child, Self.grandchild, Self.foreign])
        let sockets = LimitedSockets([Self.child: [Fixture.connected(1)]])
        let read = WatchRoundReading.read(Self.plan(), processes: Self.processes, sockets: sockets, watch: watch)
        // The grandchild was forked before the child was watched: the child's listing at once finds it.
        #expect(read.children.compactMap { try? $0.facts.get().key } == [Self.child, Self.foreign, Self.grandchild])
        #expect(read.childRoots == [Self.child: Self.shell, Self.foreign: Self.shell, Self.grandchild: Self.shell])
        // Another account's child is read, but neither watched nor its sockets read.
        #expect(read.watched == [Self.child, Self.grandchild])
        #expect(watch.started == [Self.child, Self.grandchild])
        #expect(Set(sockets.askedAbout) == [Self.child, Self.grandchild])
        #expect(read.sockets[Self.child] == .complete([Fixture.connected(1)]))
        #expect(read.childrenOverLimit == 0 && read.watchesOverLimit == 0)
    }

    @Test func `a child on a pid already known is not new, and the room for children caps what is read`() {
        let watch = ScriptedForkWatch(alive: [Self.child, Self.grandchild, Self.foreign])
        let read = WatchRoundReading.read(
            Self.plan(known: [10, 11], childRoom: 0),
            processes: Self.processes,
            sockets: LimitedSockets([:]),
            watch: watch
        )
        #expect(read.children.isEmpty)
        #expect(read.childrenOverLimit == 1)
        #expect(watch.started.isEmpty)
    }

    @Test func `with no room left under its focus process a new child is read but not watched, and counted`() {
        let watch = ScriptedForkWatch(alive: [Self.child, Self.grandchild])
        let read = WatchRoundReading.read(
            Self.plan(watchRoom: 0),
            processes: Self.processes,
            sockets: LimitedSockets([:]),
            watch: watch
        )
        #expect(read.children.count == 2)
        #expect(read.watched.isEmpty)
        #expect(read.watchesOverLimit == 1)
    }

    @Test func `a child that is gone by the time the watch starts is read, not watched, and its failure kept`() {
        let watch = ScriptedForkWatch(alive: [])
        let read = WatchRoundReading.read(
            Self.plan(),
            processes: Self.processes,
            sockets: LimitedSockets([:]),
            watch: watch
        )
        #expect(read.children.count == 2)
        #expect(read.notWatched == [Self.child: .gone])
    }

    /// A reader whose listing of the shell's children and whose reads of them were taken a moment apart: it lists
    /// `listed`, and reads each pid as `read` says.
    struct RacingReads: ProcessReader {
        var listed: [Int32]
        var read: [Int32: ProcessFacts]

        func readProcessList() -> Result<ProcessList, ReadFailure> {
            Fixture.list(Array(read.values))
        }

        func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
            readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
        }

        func readProcess(_ pid: Int32) -> ProcessReading {
            ProcessReading(pid: pid, facts: read[pid].map { .success($0) } ?? .failure(.gone))
        }

        func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
            .success(process == shell ? listed : [])
        }
    }

    @Test func `a pid another process took between the listing and the read is passed over, not taken for a child`() {
        let stranger = Fixture.facts(Fixture.key(11, started: 9), parent: Fixture.key(50, started: 1))
        let watch = ScriptedForkWatch(alive: [stranger.key])
        let read = WatchRoundReading.read(
            Self.plan(),
            processes: RacingReads(listed: [11], read: [11: stranger]),
            sockets: LimitedSockets([:]),
            watch: watch
        )
        #expect(read.children.isEmpty)
        #expect(read.readOnce == [11])
        #expect(watch.started.isEmpty)
    }

    @Test func `a read that gives another pid's process than the one listed is passed over`() {
        let elsewhere = Fixture.facts(Fixture.key(13, started: 4), parent: Self.shell)
        let read = WatchRoundReading.read(
            Self.plan(),
            processes: RacingReads(listed: [11], read: [11: elsewhere]),
            sockets: LimitedSockets([:]),
            watch: ScriptedForkWatch(alive: [elsewhere.key])
        )
        #expect(read.children.isEmpty)
        #expect(read.readOnce == [11])
    }

    @Test func `a child that reads pid 1 as its parent just after the listing named its parent keeps the one named`() {
        let orphaned = Fixture.facts(Self.child, parent: Fixture.launchd)
        let read = WatchRoundReading.read(
            Self.plan(),
            processes: RacingReads(listed: [11], read: [11: orphaned]),
            sockets: LimitedSockets([:]),
            watch: ScriptedForkWatch(alive: [Self.child])
        )
        #expect(read.children.compactMap { try? $0.facts.get().parent } == [.known(Self.shell)])
        #expect(read.childRoots[Self.child] == Self.shell)
    }

    @Test func `a round waits for registrations no longer in all than its plan allows; the rest are not tried`() {
        let children = (11 ... 16).map { Fixture.key(Int32($0), started: Int64($0)) }
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]
                + children.map { Fixture.facts($0, parent: Self.shell) }))
        // Each registration takes 40 ms; the round may wait 100 ms in all.
        let watch = ScriptedForkWatch(alive: Set(children), registration: .milliseconds(40))
        var plan = Self.plan()
        plan.registrationWait = .milliseconds(100)
        let read = WatchRoundReading.read(plan, processes: processes, sockets: LimitedSockets([:]), watch: watch)
        #expect(read.children.count == 6)
        #expect(read.watched == Set(children.prefix(2)))
        // The third was allowed what was left, 20 ms, too little; the rest were not tried.
        #expect(watch.waits == [.milliseconds(100), .milliseconds(60), .milliseconds(20)])
        #expect(read.notWatched.count == 4 && read.notWatched.values.allSatisfy { $0 == .notSupported })
    }

    @Test func `a process a look asked to watch is watched, and listed at once; rereads are read by pid`() {
        let watch = ScriptedForkWatch(alive: [Self.child])
        let read = WatchRoundReading.read(
            Self.plan(parents: [], rereads: [Self.shell, Fixture.key(99)], starts: [Self.child], known: [10, 11]),
            processes: Self.processes,
            sockets: LimitedSockets([:]),
            watch: watch
        )
        #expect(read.watched == [Self.child])
        #expect(read.children.compactMap { try? $0.facts.get().key } == [Self.grandchild])
        #expect(read.rereads[Self.shell]?.facts == .success(Fixture.facts(Self.shell)))
        #expect(read.rereads[Fixture.key(99)]?.facts == .failure(.gone))
        #expect(read.sockets.keys.sorted { $0.pid < $1.pid } == [Self.shell, Self.grandchild])
    }
}
