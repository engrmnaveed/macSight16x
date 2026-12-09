// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("Walks cut at the limit")
struct CutWalkTests {
    /// An agent under launchd and shells to depth 45 below it; the process at depth 20 runs `program`.
    struct DeepTable {
        var tree = Tree()
        var agent: ProcessKey
        var middle: ProcessKey
        var leaf: ProcessKey

        init(middleRuns program: Program) {
            agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
            var parent = agent
            var middle = agent
            for depth in 2 ... 45 {
                parent = tree.add(
                    Int32(1000 + depth),
                    at: Int64(30 + depth),
                    parent: parent,
                    depth == 20 ? program : .posixShell
                )
                if depth == 20 {
                    middle = parent
                }
            }
            self.middle = middle
            leaf = parent
        }
    }

    @Test(arguments: [Program.otherAgent, .agent])
    func `a cut walk with nothing remembered at its top writes nothing, so a whole walk later is not misled`(
        program: Program
    ) {
        let table = DeepTable(middleRuns: program)
        var leafFirst = AttributionMemory()
        var alone = AttributionMemory()

        let leafAnswer = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &leafFirst)
        let middleAfter = Fixture.resolver.resolve(table.middle, in: table.tree.snapshot, memory: &leafFirst)
        let middleAlone = Fixture.resolver.resolve(table.middle, in: table.tree.snapshot, memory: &alone)

        #expect(leafAnswer.walkEnd == .depthLimit)
        #expect(leafAnswer.strength == .incomplete)
        #expect(middleAfter == middleAlone)
        #expect(middleAfter.walkEnd == .launchd)
    }

    @Test func `a root found by a cut walk with nothing remembered says its chain is not known`() {
        let table = DeepTable(middleRuns: .otherAgent)
        var memory = AttributionMemory()

        let result = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &memory)

        #expect(result.session == Fixture.root(table.middle, FixtureRecognizer.otherAgent))
        #expect(result.enclosing == SessionChain.notKnown)
        #expect(result.strength == .incomplete)
        #expect(result.whyIncomplete == .walkStopped(.depthLimit))
        #expect(memory.isEmpty)
    }

    @Test func `a cut walk anchored at a remembered process reads and writes, and its roots carry the chain`() {
        let table = DeepTable(middleRuns: .otherAgent)
        var memory = AttributionMemory()
        // Resolve every process as it starts.
        for record in table.tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: table.tree.snapshot, memory: &memory)
        }

        let result = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &memory)

        #expect(result.walkEnd == .depthLimitAnchored)
        #expect(result.session == Fixture.root(table.middle, FixtureRecognizer.otherAgent))
        #expect(result.enclosing == Fixture.inside(Fixture.root(table.agent)))
        #expect(memory.session(of: table.leaf) == result.session)
    }

    @Test func `a cut walk that is not anchored still reads what was remembered inside it, and writes nothing`() {
        let table = DeepTable(middleRuns: .otherAgent)
        var memory = AttributionMemory()
        for record in table.tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: table.tree.snapshot, memory: &memory)
        }
        // The leaf's walk reaches depth 13. Forget that process, so the walk is not anchored, but keep the rest.
        memory.forget(Tree.key(1013, at: 43))
        let before = memory.entries

        let result = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &memory)

        #expect(result.walkEnd == .depthLimit)
        #expect(result.session == Fixture.root(table.middle, FixtureRecognizer.otherAgent))
        #expect(result.strength == .remembered)
        #expect(result.enclosing == Fixture.inside(Fixture.root(table.agent)))
        #expect(memory.entries == before)
    }

    @Test func `the agent's own program again past the cut is no second root once its ancestors are known`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var parent = agent
        for step in 0 ..< 35 {
            parent = tree.add(Int32(1000 + step), at: Int64(30 + step), parent: parent, .posixShell)
        }
        let again = tree.add(900, at: 100, parent: parent, .agent)
        let tool = tree.add(901, at: 101, parent: again, .curl)
        var memory = AttributionMemory()

        let first = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)
        #expect(first.session == Fixture.root(again))
        #expect(first.strength == .incomplete)
        #expect(memory.isEmpty)

        for record in tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: tree.snapshot, memory: &memory)
        }
        let later = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)

        #expect(later.session == Fixture.root(agent))
        #expect(later.strength == .remembered)
    }

    @Test func `a hop to a responsible process cut by the shared budget writes nothing`() {
        // A process at depth 20 below an agent runs another agent; a helper 20 links below launchd on another
        // branch names it responsible, so the hop has 11 links left and is cut.
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var parent = agent
        for depth in 2 ... 20 {
            parent = tree.add(
                Int32(1000 + depth),
                at: Int64(30 + depth),
                parent: parent,
                depth == 20 ? .otherAgent : .posixShell
            )
        }
        let inner = parent
        var branch = Tree.launchd
        for step in 0 ..< 20 {
            branch = tree.add(Int32(3000 + step), at: Int64(200 + step), parent: branch, .posixShell)
        }
        let helper = tree.add(3999, at: 300, parent: branch, .worker, responsible: inner)
        var helperFirst = AttributionMemory()
        var alone = AttributionMemory()

        let viaHop = Fixture.resolver.resolve(helper, in: tree.snapshot, memory: &helperFirst)
        let innerAfter = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &helperFirst)
        let innerAlone = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &alone)

        #expect(viaHop.session == Fixture.root(inner, FixtureRecognizer.otherAgent))
        #expect(viaHop.link == .responsibleProcess(inner))
        #expect(viaHop.walkEnd == .depthLimit)
        #expect(viaHop.strength == .incomplete)
        #expect(innerAfter == innerAlone)
        #expect(innerAlone.enclosing == Fixture.inside(Fixture.root(agent)))
    }
}
