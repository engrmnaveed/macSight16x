// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// The time a change of registry file is compared with (docs/engineering/actors-and-agents.md §2, "When the doubt of a
// change ends"): the latest start of every process a walk read before it, on either of an answer's two walks, never
// lowered; and what a walk that was cut short, with nothing to compare, says after it.

@Suite("The time a registry change is compared with")
struct LineageChangeTimeTests {
    @Test func `a process read only through the responsible-process hop counts toward the change's time`() {
        var tree = Tree()
        // Responsible for the worker, so ordered before it; the wall clock was set back between the two, so it reads as
        // the later start. With a table that orders by the wall clock the hop's processes all read as earlier than the
        // worker, whose own walk already counted.
        let helper = tree.add(700, at: 60, parent: Tree.launchd, .systemDaemon)
        let worker = tree.add(701, at: 40, parent: Tree.launchd, .worker, responsible: helper)
        let agent = tree.add(710, at: 50, parent: Tree.launchd, .agent)
        var memory = AttributionMemory()
        let first = Fixture.resolver.resolve(worker, in: OrderedTable(tree), memory: &memory)
        #expect(first.link == .responsibleProcess(helper))

        memory.noteRegistryChange()

        #expect(memory.latestStartBeforeChange == helper.startMicroseconds)
        // Started after the worker and before the helper, which the file used before was applied to.
        let answer = Fixture.resolver.resolve(agent, in: OrderedTable(tree), memory: &memory)
        #expect(answer.actor == Fixture.session(agent))
        #expect(answer.enclosing?.isComplete == false)
    }

    @Test func `a process above the one a walk starts from counts toward the change's time`() {
        var tree = Tree()
        // The wall clock was set back between the two, so the shell reads as the later start of the two.
        let shell = tree.add(700, at: 60, parent: Tree.launchd, .zsh)
        let worker = tree.add(701, at: 40, parent: shell, .worker)
        let agent = tree.add(710, at: 50, parent: Tree.launchd, .agent)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(worker, in: OrderedTable(tree), memory: &memory)

        memory.noteRegistryChange()

        #expect(memory.latestStartBeforeChange == shell.startMicroseconds)
        // Started after the worker and before the shell, which the file used before was applied to.
        let answer = Fixture.resolver.resolve(agent, in: OrderedTable(tree), memory: &memory)
        #expect(answer.actor == Fixture.session(agent))
        #expect(answer.enclosing?.isComplete == false)
    }

    @Test(arguments: [false, true])
    func `a later walk that meets earlier starts never lowers the change's time`(changedBetween: Bool) {
        var tree = Tree()
        let early = tree.add(700, at: 20, parent: Tree.launchd, .worker)
        let late = tree.add(710, at: 60, parent: Tree.launchd, .worker)
        let agent = tree.add(720, at: 40, parent: Tree.launchd, .agent)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(late, in: tree.snapshot, memory: &memory)
        if changedBetween {
            memory.noteRegistryChange()
        }
        _ = Fixture.resolver.resolve(early, in: tree.snapshot, memory: &memory)

        memory.noteRegistryChange()

        #expect(memory.latestStartBeforeChange == late.startMicroseconds)
        let answer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)
        #expect(answer.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }

    @Test(arguments: [false, true])
    func `a cut walk that met no remembered process keeps the doubt, though all it read started later`(changed: Bool) {
        var tree = Tree()
        let before = tree.add(600, at: 5, parent: Tree.launchd, .worker)
        // A chain of shells one link longer than a walk may follow, in no session, all started after the change.
        var parent = Tree.launchd
        for step in 0 ... LineageResolver<FixtureRecognizer>.depthLimit {
            parent = tree.add(Int32(700 + step), at: Int64(20 + step), parent: parent, .zsh)
        }
        let worker = tree.add(900, at: 100, parent: parent, .worker)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(before, in: tree.snapshot, memory: &memory)
        if changed {
            memory.noteRegistryChange()
        }

        let noted = Fixture.resolver.resolveNotingLoss(worker, in: tree.snapshot, memory: &memory)

        // The walk could not compare what lies past the cut. With no change, the same answer is in no doubt.
        #expect(noted.answer.walkEnd == .depthLimit)
        #expect(noted.answer.session == nil)
        #expect(noted.mayHaveLostSession == changed)
    }
}
