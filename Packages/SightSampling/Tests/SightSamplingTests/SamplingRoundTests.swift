// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// A round of the fork watch as a small look between two looks: the rules of a look for the few processes it read,
/// nothing said of the rest, and every stream through both audits.
struct SamplingRoundTests {
    static let shell = Fixture.key(10)
    static let child = Fixture.key(11, started: 2)
    static let grandchild = Fixture.key(12, started: 3)

    /// A reading of these facts.
    static func reading(_ facts: ProcessFacts) -> ProcessReading {
        ProcessReading(pid: facts.key.pid, facts: .success(facts))
    }

    /// A run whose first look saw the shell alone.
    static func started() -> Run {
        var run = Run()
        run.look(0, Fixture.findings([Fixture.facts(shell)]))
        return run
    }

    @Test func `a child a round finds is reported at the round's moment, after its parent's exec`() {
        var run = Self.started()
        let outcome = run.round(0.25, RoundFindings(
            children: [Self.reading(Fixture.facts(Self.child, parent: Self.shell, program: "example-fetch"))],
            rereads: [Self.shell: Self.reading(Fixture.facts(Self.shell, program: "example-other"))],
            sockets: [Self.child: .complete([])]
        ))
        #expect(outcome.processEvents.map(\.summary) == ["changed 10", "appeared 11"])
        let moments = outcome.processEvents.compactMap { event -> Date? in
            if case let .appeared(process) = event {
                process.firstSeen
            } else {
                nil
            }
        }
        #expect(moments == [Fixture.at(0.25)])
        #expect(run.state.lastWatchRound == Fixture.at(0.25))
        #expect(run.state.lastCompletedLook == Fixture.at(0))
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a child's connection is reported by the round that reads it, ended by the one that finds it gone`() {
        var run = Self.started()
        let child = Fixture.facts(Self.child, parent: Self.shell)
        run.round(0.1, RoundFindings(children: [Self.reading(child)], sockets: [Self.child: .complete([])]))
        let connected = run.round(0.12, RoundFindings(
            rereads: [Self.child: Self.reading(child)],
            sockets: [Self.child: .complete([Fixture.connected(1)])]
        ))
        #expect(connected.processEvents.isEmpty)
        #expect(connected.connectionEvents.map(\.summary) == ["appeared 10"])
        let gone = run.round(0.14, RoundFindings(
            rereads: [Self.child: ProcessReading(pid: 11, facts: .failure(.gone))]
        ))
        #expect(gone.processEvents.map(\.summary) == ["exited 11"])
        #expect(gone.connectionEvents.map(\.summary) == ["ended 10"])
        if case let .ended(connection)? = gone.connectionEvents.first {
            #expect(connection.end == ConnectionEnd(time: Fixture.at(0.14), isExact: false))
            #expect(connection.firstSeen == Fixture.at(0.12))
        }
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a round that reads nothing new sends nothing, and leaves the rest alone`() {
        var run = Run()
        let other = Fixture.key(30, started: 4)
        run.look(0, Fixture.findings(
            [Fixture.facts(Self.shell), Fixture.facts(other)],
            sockets: [other: .complete([Fixture.connected(5)])]
        ))
        let child = Fixture.facts(Self.child, parent: Self.shell)
        run.round(0.1, RoundFindings(
            children: [Self.reading(child)],
            sockets: [Self.child: .complete([Fixture.connected(1)])]
        ))
        for moment in [0.12, 0.14, 0.2] {
            let again = run.round(moment, RoundFindings(
                rereads: [Self.child: Self.reading(child)],
                sockets: [Self.child: .complete([Fixture.connected(1)])]
            ))
            #expect(again.processEvents.isEmpty && again.connectionEvents.isEmpty)
        }
        // What no round read stays as the look left it.
        #expect(run.state.openConnections.count == 2)
        #expect(run.state.runningProcesses.first { $0.key == other }?.lastSeen == Fixture.at(0))
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `an exit the watch noticed ends the process, not exactly, whatever a read of it said`() {
        var run = Self.started()
        let child = Fixture.facts(Self.child, parent: Self.shell)
        run.round(0.1, RoundFindings(children: [Self.reading(child)], sockets: [Self.child: .complete([])]))
        let outcome = run.round(0.3, RoundFindings(
            rereads: [Self.child: Self.reading(child)],
            exits: [Self.child]
        ))
        #expect(outcome.processEvents.map(\.summary) == ["exited 11"])
        if case let .exited(process)? = outcome.processEvents.first {
            #expect(process.exit == ProcessExit(time: Fixture.at(0.3), isExact: false))
        }
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a process read again under another key on its pid has exited, and the new one is left to the pass`() {
        var run = Self.started()
        let child = Fixture.facts(Self.child, parent: Self.shell)
        run.round(0.1, RoundFindings(children: [Self.reading(child)], sockets: [Self.child: .complete([])]))
        let reused = Fixture.facts(Fixture.key(11, started: 9), parent: Self.shell)
        let outcome = run.round(0.2, RoundFindings(rereads: [Self.child: Self.reading(reused)]))
        #expect(outcome.processEvents.map(\.summary) == ["exited 11"])
        #expect(!run.state.runningProcesses.contains { $0.key.pid == 11 })
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a new child on a pid the stream still gives to a process that exited unseen ends that one first`() {
        var run = Run()
        let old = Fixture.key(12, started: 1)
        run.look(0, Fixture.findings([Fixture.facts(Self.shell), Fixture.facts(old)]))
        let newer = Fixture.facts(Fixture.key(12, started: 5), parent: Self.shell)
        let outcome = run.round(
            0.2,
            RoundFindings(children: [Self.reading(newer)], sockets: [newer.key: .complete([])])
        )
        #expect(outcome.processEvents.map(\.summary) == ["exited 12", "appeared 12"])
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a round before the first look, or not after the latest moment, sends nothing and changes nothing`() {
        var fresh = SamplingState(configuration: Fixture.configuration())
        let child = Fixture.facts(Self.child, parent: Self.shell)
        let before = fresh
        #expect(fresh.watchRound(at: Fixture.at(1), found: RoundFindings(children: [Self.reading(child)])) ==
            .notCompleted)
        #expect(fresh == before)
        var run = Self.started()
        run.round(0.5, RoundFindings(children: [Self.reading(child)]))
        let state = run.state
        for moment in [0.5, 0.4, 0] {
            #expect(run.round(moment, RoundFindings(exits: [Self.child])) == .notCompleted)
        }
        #expect(run.state == state)
        // Nor may a look come at or before the latest round.
        #expect(run.look(0.5, Fixture.findings([Fixture.facts(Self.shell)])) == .notCompleted)
    }

    @Test func `no gap starts before the latest round`() {
        var run = Self.started()
        run.round(
            2,
            RoundFindings(rereads: [Self.shell: Self.reading(Fixture.facts(Self.shell, program: "example-b"))])
        )
        let outcome = run.look(
            7,
            Fixture.findings([Fixture.facts(Self.shell, program: "example-b")]),
            causes: .wokeLate
        )
        let gap = ObservationGap(from: Fixture.at(2), to: Fixture.at(7), reason: .notRunning)
        #expect(gap != nil)
        #expect(outcome.processEvents.first == gap.map { .gap($0) })
        #expect(outcome.connectionEvents.first == gap.map { .gap($0) })
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a round admits a child only into the room the stream has, and the rest wait`() {
        var run = Run(limit: 2)
        run.look(0, Fixture.findings([Fixture.facts(Self.shell)]))
        let children = [Self.child, Self.grandchild].map { Fixture.facts($0, parent: Self.shell) }
        let outcome = run.round(0.1, RoundFindings(
            children: children.map(Self.reading),
            sockets: Dictionary(uniqueKeysWithValues: children.map { ($0.key, SocketsReading.complete([])) })
        ))
        #expect(outcome.processEvents.map(\.summary) == ["appeared 11"])
        #expect(run.state.processesWaiting.map(\.key) == [Self.grandchild])
        // A waiting child found gone is dropped, never reported.
        let gone = run.round(0.2, RoundFindings(exits: [Self.grandchild]))
        #expect(gone.processEvents.isEmpty)
        #expect(run.state.processesWaiting.isEmpty)
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `the parent of a child a round put to wait is kept past its minute, until the child is reported`() {
        var run = Run(limit: 2)
        let other = Fixture.key(20, started: 4)
        run.look(0, Fixture.findings([Fixture.facts(Self.shell), Fixture.facts(other)]))
        // The shell forks and exits; with no room, its child waits outside the table, which nothing else names it in.
        let child = Fixture.facts(Self.child, parent: Self.shell)
        let forked = run.round(0.1, RoundFindings(
            children: [Self.reading(child)],
            exits: [Self.shell],
            sockets: [Self.child: .complete([])]
        ))
        #expect(forked.processEvents.map(\.summary) == ["exited 10"])
        #expect(run.state.processesWaiting.map(\.key) == [Self.child])
        // A round past the shell's minute, before the next look, changes the table: the shell is still kept.
        let later = run.round(60.2, RoundFindings(
            rereads: [other: Self.reading(Fixture.facts(other, program: "example-other"))]
        ))
        #expect(later.processEvents.map(\.summary) == ["changed 20"])
        #expect(run.state.table.process(Self.shell) != nil, "the waiting child's parent is kept")
        // The next look makes room: the child is reported, and its parent is still there to be found.
        let look = run.look(61, Fixture.findings([child]))
        #expect(look.processEvents.map(\.summary).contains("appeared 11"))
        #expect(run.state.table.process(Self.shell) != nil, "the reported child's parent is kept")
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a socket a child inherited stays one connection, carried by the child when its parent lets go`() {
        var run = Run()
        run.look(
            0,
            Fixture.findings([Fixture.facts(Self.shell)], sockets: [Self.shell: .complete([Fixture.connected(1)])])
        )
        let child = Fixture.facts(Self.child, parent: Self.shell)
        let first = run.round(0.1, RoundFindings(
            children: [Self.reading(child)],
            sockets: [Self.child: .complete([Fixture.connected(1)])]
        ))
        #expect(first.connectionEvents.isEmpty)
        // The shell exits; the child still holds the socket.
        let handed = run.round(0.2, RoundFindings(
            rereads: [Self.child: Self.reading(child)],
            exits: [Self.shell],
            sockets: [Self.child: .complete([Fixture.connected(1)])]
        ))
        #expect(handed.processEvents.map(\.summary) == ["exited 10"])
        #expect(handed.connectionEvents.isEmpty)
        #expect(run.state.openConnections.first?.process == .known(Self.shell))
        let closed = run.round(0.3, RoundFindings(
            rereads: [Self.child: Self.reading(child)],
            sockets: [Self.child: .complete([])]
        ))
        #expect(closed.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `the next look takes over: a child the round reported is read again, and one it missed is reported`() {
        var run = Self.started()
        let child = Fixture.facts(Self.child, parent: Self.shell)
        run.round(0.1, RoundFindings(children: [Self.reading(child)], sockets: [Self.child: .complete([])]))
        let grandchild = Fixture.facts(Self.grandchild, parent: Self.child)
        let look = run.look(5, Fixture.findings([Fixture.facts(Self.shell), child, grandchild]))
        #expect(look.processEvents.map(\.summary) == ["appeared 12"])
        #expect(run.state.runningProcesses.first { $0.key == Self.child }?.firstSeen == Fixture.at(0.1))
        #expect(run.violations.isEmpty, "\(run.violations)")
    }
}
