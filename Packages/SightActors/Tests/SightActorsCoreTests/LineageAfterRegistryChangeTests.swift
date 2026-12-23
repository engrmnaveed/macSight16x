// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

// When the doubt of a change of registry file ends (docs/engineering/actors-and-agents.md §2, "When the doubt of a
// change ends"). The change is compared with the latest start of any process a walk read before it. A chain built
// afterwards and a join keep the doubt unless the walk reached launchd or a remembered process and every process it
// reached, the parent it stopped at included, started later. Equal is no later. So does an answer of no session with a
// table that keeps no programs a process left, as the snapshot here; SessionEngineReplacedProgramTests has the rest.

@Suite("When the doubt of a registry change ends")
struct LineageAfterRegistryChangeTests {
    /// The terminal (10, 11, 12), an agent (20), its tool (21) and its agent child (22), each read; then a change.
    static func changed() -> AttributionMemoryRegistryChangeTests.Resolved {
        var resolved = AttributionMemoryRegistryChangeTests.Resolved()
        resolved.memory.noteRegistryChange()
        return resolved
    }

    /// A terminal window opened at `second` and the next two seconds: launchd → terminal → login → shell.
    static func newTerminal(in tree: inout Tree, firstPid: Int32, at second: Int64) -> ProcessKey {
        let terminal = tree.add(firstPid, at: second, parent: Tree.launchd, .terminal)
        let login = tree.add(firstPid + 1, at: second + 1, parent: terminal, .login)
        return tree.add(firstPid + 2, at: second + 2, parent: login, .zsh)
    }

    @Test func `the change is compared with the latest start a walk read before it, and a later change raises it`() {
        var resolved = AttributionMemoryRegistryChangeTests.Resolved()
        #expect(resolved.memory.latestStartBeforeChange == nil)

        resolved.memory.noteRegistryChange()
        #expect(resolved.memory.latestStartBeforeChange == resolved.inner.startMicroseconds)

        // Nothing read since: a second change keeps the time.
        resolved.memory.noteRegistryChange()
        #expect(resolved.memory.latestStartBeforeChange == resolved.inner.startMicroseconds)

        let later = resolved.tree.add(800, at: 30, parent: Tree.launchd, .agent)
        _ = Fixture.resolver.resolve(later, in: resolved.tree.snapshot, memory: &resolved.memory)
        resolved.memory.noteRegistryChange()
        #expect(resolved.memory.latestStartBeforeChange == later.startMicroseconds)
        #expect(resolved.memory.registryChanges == 3)
    }

    @Test func `after a change, an agent whose whole walk started later has a complete chain, and so do its tools`() {
        var resolved = Self.changed()
        let shell = Self.newTerminal(in: &resolved.tree, firstPid: 800, at: 30)
        let agent = resolved.tree.add(803, at: 33, parent: shell, .agent)
        let tool = resolved.tree.add(804, at: 34, parent: agent, .curl)
        let inner = resolved.tree.add(805, at: 35, parent: agent, .otherAgent)

        let answers = [agent, tool, inner].map {
            Fixture.resolver.resolve($0, in: resolved.tree.snapshot, memory: &resolved.memory)
        }

        #expect(answers[0].actor == Fixture.session(agent))
        #expect(answers[0].enclosing == SessionChain.none)
        #expect(answers[1].actor == Fixture.session(agent))
        #expect(answers[1].enclosing == SessionChain.none)
        #expect(answers[2].enclosing == Fixture.inside(Fixture.root(agent)))
        // The chains held from before the change keep their doubt.
        #expect(resolved.memory.chain(of: Fixture.root(resolved.agent))?.isComplete == false)
    }

    @Test func `after a change, an agent whose walk's top started no later still says its chain may be incomplete`() {
        var resolved = Self.changed()
        // Started after the change, from the terminal that was read before it.
        let shell = Tree.key(502, at: 12)
        let agent = resolved.tree.add(800, at: 40, parent: shell, .agent)
        // And a new agent's tool, which joins it, under a shell that was read before the change.
        let tool = resolved.tree.add(801, at: 41, parent: agent, .curl)

        let answer = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)
        let joined = Fixture.resolver.resolve(tool, in: resolved.tree.snapshot, memory: &resolved.memory)

        #expect(answer.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
        #expect(joined.enclosing?.isComplete == false)
    }

    @Test(arguments: [(Int64(22), false), (23, true)])
    func `a process that started in the very microsecond the change is compared with keeps the doubt`(
        second: Int64, complete: Bool
    ) {
        var resolved = Self.changed()
        // Another pid, started at the same microsecond as the latest process read (22), or one second later.
        let agent = resolved.tree.add(900, at: second, parent: Tree.launchd, .agent)

        let answer = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)

        #expect(answer.actor == Fixture.session(agent))
        #expect(answer.enclosing?.sessions == [])
        #expect(answer.enclosing?.isComplete == complete)
    }

    @Test func `after two changes, what was read between them keeps the doubt, and what started after both does not`() {
        var resolved = Self.changed()
        let between = resolved.tree.add(800, at: 30, parent: Tree.launchd, .agent)
        let first = Fixture.resolver.resolve(between, in: resolved.tree.snapshot, memory: &resolved.memory)
        #expect(first.enclosing == SessionChain.none)

        resolved.memory.noteRegistryChange()
        let tool = resolved.tree.add(801, at: 31, parent: between, .curl)
        let same = resolved.tree.add(802, at: 30, parent: Tree.launchd, .agent)
        let after = resolved.tree.add(803, at: 31, parent: Tree.launchd, .agent)
        let answers = [between, tool, same, after].map {
            Fixture.resolver.resolve($0, in: resolved.tree.snapshot, memory: &resolved.memory)
        }

        #expect(answers.map { $0.enclosing?.isComplete } == [false, false, false, true])
    }

    @Test func `a walk that stops at a parent gone and not remembered keeps the doubt, though all it read is later`() {
        var resolved = Self.changed()
        let shell = resolved.tree.add(800, at: 40, parent: Tree.launchd, .zsh)
        let agent = resolved.tree.add(801, at: 41, parent: shell, .agent)
        let own = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)
        #expect(own.enclosing == SessionChain.none)
        // The shell, in no session, leaves the table: nothing is remembered for it.
        resolved.tree.remove(shell)
        let tool = resolved.tree.add(802, at: 42, parent: agent, .curl)

        let joined = Fixture.resolver.resolve(tool, in: resolved.tree.snapshot, memory: &resolved.memory)
        let again = Fixture.resolver.resolve(tool, in: resolved.tree.snapshot, memory: &resolved.memory)
        let root = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)

        // The walk could not compare what lay above the shell, so the join keeps the doubt, and keeps it while the
        // tool stays in the session; the session's own chain is unchanged.
        #expect(joined.walkEnd == .parentGone)
        #expect(joined.actor == Fixture.session(agent))
        #expect(joined.enclosing?.isComplete == false)
        #expect(again.enclosing?.isComplete == false)
        #expect(root.enclosing == SessionChain.none)
    }

    @Test func `with a table that keeps no past, only a walk that started later leaves no session out of doubt`() {
        var resolved = Self.changed()
        let fresh = resolved.tree.add(800, at: 40, parent: Tree.launchd, .worker)
        let underOld = resolved.tree.add(801, at: 41, parent: Tree.key(502, at: 12), .worker)
        let unknownParent = resolved.tree.add(802, at: 42, parent: .unknown(.notReported), .worker)
        let clockSetBack = resolved.tree.add(803, at: 15, parent: Tree.launchd, .worker)

        let doubts = [fresh, underOld, unknownParent, clockSetBack].map {
            Fixture.resolver.resolveNotingLoss($0, in: resolved.tree.snapshot, memory: &resolved.memory)
        }

        #expect(doubts.allSatisfy { $0.answer.session == nil })
        #expect(doubts.map(\.mayHaveLostSession) == [false, true, true, true])
    }

    @Test func `of a process the table does not hold, no session is in doubt after a change, and not before one`() {
        var resolved = AttributionMemoryRegistryChangeTests.Resolved()
        let gone = Tree.key(900, at: 50)
        let table = resolved.tree.snapshot
        #expect(!Fixture.resolver.resolveNotingLoss(gone, in: table, memory: &resolved.memory).mayHaveLostSession)

        resolved.memory.noteRegistryChange()
        #expect(Fixture.resolver.resolveNotingLoss(gone, in: table, memory: &resolved.memory).mayHaveLostSession)
        // Nor can anything be asked about an answer kept for one.
        #expect(Fixture.resolver.mayHaveMissedSession(of: gone, in: table, memory: resolved.memory))
    }

    @Test func `before any change, and with no loss, an answer of no session is not in doubt`() {
        var resolved = AttributionMemoryRegistryChangeTests.Resolved()
        let unknownParent = resolved.tree.add(802, at: 42, parent: .unknown(.notReported), .worker)

        let noted = Fixture.resolver.resolveNotingLoss(
            unknownParent, in: resolved.tree.snapshot, memory: &resolved.memory
        )

        #expect(noted.answer.session == nil)
        #expect(!noted.mayHaveLostSession)
    }

    @Test func `a clock set back keeps the doubt for an agent that reads as started before the change`() {
        var resolved = Self.changed()
        // Started after the change, but the wall clock was set back: its start reads 15, before the latest read.
        let agent = resolved.tree.add(800, at: 15, parent: Tree.launchd, .agent)

        let answer = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)

        #expect(answer.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }

    @Test func `with a table that orders processes without the wall clock, a remembered parent counts its own start`() {
        var tree = Tree()
        let before = tree.add(700, at: 50, parent: Tree.launchd, .worker)
        let agent = tree.add(710, at: 60, parent: Tree.launchd, .agent)
        // Started after the agent, as the table orders them, though the wall clock, set back, reads it earlier.
        let tool = tree.add(711, at: 40, parent: agent, .curl)
        let child = tree.add(712, at: 70, parent: tool, .curl)
        var table = OrderedTable(tree)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(before, in: table, memory: &memory)
        memory.noteRegistryChange()
        let session = Fixture.resolver.resolve(agent, in: table, memory: &memory)
        let joined = Fixture.resolver.resolve(tool, in: table, memory: &memory)
        #expect(session.enclosing == SessionChain.none)
        #expect(joined.enclosing?.isComplete == false)

        // The tool leaves the table and stays remembered; its child walks up to it and stops there.
        tree.remove(tool)
        table.snapshot = tree.snapshot
        let answer = Fixture.resolver.resolve(child, in: table, memory: &memory)

        #expect(answer.walkEnd == .remembered)
        #expect(answer.actor == Fixture.session(agent))
        #expect(answer.enclosing?.isComplete == false)
    }

    @Test func `a session found through the responsible process is complete only when both walks started later`() {
        var resolved = Self.changed()
        let agent = resolved.tree.add(800, at: 40, parent: Tree.launchd, .agent)
        _ = Fixture.resolver.resolve(agent, in: resolved.tree.snapshot, memory: &resolved.memory)
        let fresh = resolved.tree.add(801, at: 41, parent: Tree.launchd, .systemDaemon, responsible: agent)
        let underOld = resolved.tree.add(802, at: 42, parent: Tree.key(502, at: 12), .worker, responsible: agent)

        let answers = [fresh, underOld].map {
            Fixture.resolver.resolve($0, in: resolved.tree.snapshot, memory: &resolved.memory)
        }

        #expect(answers.allSatisfy { $0.actor == Fixture.session(agent) })
        #expect(answers.map { $0.enclosing?.isComplete } == [true, false])
    }
}

@Suite("What the end of a change's doubt leaves alone")
struct LineageChangeOtherDoubtTests {
    @Test func `a memory that dropped a process keeps every chain built afresh in doubt, whenever its walk started`() {
        var tree = Tree()
        let first = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let second = tree.add(710, at: 21, parent: Tree.launchd, .otherAgent)
        var memory = AttributionMemory(capacity: 1)
        _ = Fixture.resolver.resolve(first, in: tree.snapshot, memory: &memory)
        _ = Fixture.resolver.resolve(second, in: tree.snapshot, memory: &memory)
        #expect(memory.evictions == 1)
        memory.noteRegistryChange()
        let later = tree.add(720, at: 40, parent: Tree.launchd, .agent)

        let answer = Fixture.resolver.resolve(later, in: tree.snapshot, memory: &memory)

        #expect(answer.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }

    @Test func `a root that started before the memory began keeps its doubt after a change that nothing preceded`() {
        var tree = Tree()
        let early = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let late = tree.add(710, at: 40, parent: Tree.launchd, .agent)
        var memory = AttributionMemory(began: Tree.key(1, at: 30).startDate)
        // Nothing was read under the file used before, so the change casts no doubt of its own.
        memory.noteRegistryChange()
        #expect(memory.latestStartBeforeChange == Int64.min)

        let answers = [early, late].map { Fixture.resolver.resolve($0, in: tree.snapshot, memory: &memory) }

        #expect(answers.map { $0.enclosing?.isComplete } == [false, true])
    }
}
