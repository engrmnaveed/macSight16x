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
    func `a cut walk that meets nothing remembered writes nothing, so a whole walk later is not misled`(
        program: Program
    ) {
        let table = DeepTable(middleRuns: program)
        var leafFirst = AttributionMemory()
        var alone = AttributionMemory()

        let leafAnswer = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &leafFirst)
        #expect(leafFirst.isEmpty)
        let middleAfter = Fixture.resolver.resolve(table.middle, in: table.tree.snapshot, memory: &leafFirst)
        let middleAlone = Fixture.resolver.resolve(table.middle, in: table.tree.snapshot, memory: &alone)

        #expect(leafAnswer.walkEnd == .depthLimit)
        #expect(leafAnswer.strength == .incomplete)
        #expect(middleAfter == middleAlone)
        #expect(middleAfter.walkEnd == .launchd)
    }

    @Test(arguments: [Program.otherAgent, .agent])
    func `after a cut walk that met nothing remembered, resolving in fork order changes no answer`(
        program: Program
    ) {
        let table = DeepTable(middleRuns: program)
        var leafFirst = AttributionMemory()
        var forkOrderOnly = AttributionMemory()
        _ = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &leafFirst)

        for record in table.tree.processes {
            let after = Fixture.resolver.resolve(record.key, in: table.tree.snapshot, memory: &leafFirst)
            let only = Fixture.resolver.resolve(record.key, in: table.tree.snapshot, memory: &forkOrderOnly)
            #expect(after == only, "pid \(record.key.pid)")
        }
        #expect(leafFirst.entries == forkOrderOnly.entries)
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

    @Test func `a cut walk rests on a remembered process wherever on the walk it is, and writes only below it`() {
        // Depth 20 runs the agent's own program again, so it is a member of the agent's session.
        let table = DeepTable(middleRuns: .agent)
        var memory = AttributionMemory()
        for record in table.tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: table.tree.snapshot, memory: &memory)
        }
        // The leaf's walk reaches depth 13. Forget depths 13 to 20 and the leaf, so the highest process on the
        // walk with a remembered session is at depth 21, and above it the walk sees only the agent's program.
        let above = (13 ... 20).map { Tree.key(Int32(1000 + $0), at: Int64(30 + $0)) }
        for key in above + [table.leaf] {
            memory.forget(key)
        }

        let result = Fixture.resolver.resolve(table.leaf, in: table.tree.snapshot, memory: &memory)

        #expect(result.walkEnd == .depthLimitAnchored)
        #expect(result.session == Fixture.root(table.agent))
        #expect(result.strength == .remembered)
        #expect(memory.session(of: table.leaf) == result.session)
        #expect(above.allSatisfy { memory.session(of: $0) == nil })
    }

    @Test(arguments: [false, true])
    func `a cut walk whose top is its only remembered process rests on it, and writes everything below it`(
        topRunsAnotherAgent: Bool
    ) {
        // Left over from M2-04. An agent and 40 shells below it; only the shell at depth 8 has been resolved, so
        // the leaf's walk, cut after 32 links, meets a remembered process only at its very top. That process is
        // either a member of the agent's session or the root of another agent's session.
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var chain: [ProcessKey] = []
        var parent = agent
        for depth in 1 ... 40 {
            let program: Program = depth == 8 && topRunsAnotherAgent ? .otherAgent : .posixShell
            parent = tree.add(Int32(1000 + depth), at: Int64(30 + depth), parent: parent, program)
            chain.append(parent)
        }
        let top = chain[7]
        let leaf = chain[39]
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(top, in: tree.snapshot, memory: &memory)
        let below = chain[8 ... 39]
        #expect(below.allSatisfy { memory.session(of: $0) == nil })

        let result = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &memory)

        let session = topRunsAnotherAgent ? Fixture.root(top, FixtureRecognizer.otherAgent) : Fixture.root(agent)
        #expect(result.walkEnd == .depthLimitAnchored)
        #expect(result.session == session)
        #expect(result.enclosing == (topRunsAnotherAgent ? Fixture.inside(Fixture.root(agent)) : SessionChain.none))
        // The walk read the root itself when the top is the root; otherwise the session rests on the top's entry.
        #expect(result.link == (topRunsAnotherAgent ? .ancestor(depth: 32) : .remembered))
        #expect(result.strength == (topRunsAnotherAgent ? .observed : .remembered))
        #expect(below.allSatisfy { memory.session(of: $0) == session })
    }

    @Test func `a remembered answer from a cut walk gives no reason to call it incomplete`() throws {
        let fixture = AgentChain(length: 40)
        let leaf = try #require(fixture.chain.last)
        var memory = AttributionMemory()
        for record in fixture.tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: fixture.tree.snapshot, memory: &memory)
        }

        let result = Fixture.resolver.resolve(leaf, in: fixture.tree.snapshot, memory: &memory)

        #expect(result.walkEnd == .depthLimitAnchored)
        #expect(result.link == .remembered)
        #expect(result.strength == .remembered)
        #expect(result.whyIncomplete == nil)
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

    @Test func `a hop cut by the shared budget that meets a remembered process reads and writes from it`() {
        // Ten shells in no session, the agent, a shell and a worker never resolved. A helper 20 links below
        // launchd on another branch names the worker responsible, so the hop has 11 links and is cut above the
        // agent.
        var line = Line()
        line.add(10, .posixShell)
        let agent = line.add(.agent)
        line.add(.posixShell)
        let worker = line.add(.worker)
        var memory = AttributionMemory()
        for record in line.tree.processes where record.key != worker {
            _ = Fixture.resolver.resolve(record.key, in: line.tree.snapshot, memory: &memory)
        }
        var branch = Tree.launchd
        for step in 0 ..< 20 {
            branch = line.tree.add(Int32(3000 + step), at: Int64(200 + step), parent: branch, .posixShell)
        }
        let helper = line.tree.add(3999, at: 300, parent: branch, .worker, responsible: worker)

        let result = Fixture.resolver.resolve(helper, in: line.tree.snapshot, memory: &memory)

        #expect(result.session == Fixture.root(agent))
        #expect(result.link == .responsibleProcess(worker))
        #expect(result.walkEnd == .depthLimitAnchored)
        #expect(result.strength == .observed)
        #expect(memory.session(of: worker) == Fixture.root(agent))
        #expect(memory.session(of: helper) == nil)
    }
}

/// Processes in one line under launchd, each the child of the one before, in the order they were forked.
struct Line {
    var tree = Tree()
    private(set) var last = Tree.launchd
    private var nextPid: Int32 = 1000

    /// Adds `count` processes running `program`, each under the one before, and returns the last of them.
    @discardableResult
    mutating func add(_ count: Int, _ program: Program) -> ProcessKey {
        for _ in 0 ..< count {
            last = tree.add(nextPid, at: Int64(nextPid - 990), parent: last, program)
            nextPid += 1
        }
        return last
    }

    /// Adds one process running `program` under the last one, and returns it.
    @discardableResult
    mutating func add(_ program: Program) -> ProcessKey {
        add(1, program)
    }

    /// Resolves every process in the order it was forked, and returns each answer.
    func resolveInForkOrder(into memory: inout AttributionMemory) -> [ProcessKey: Attribution] {
        var answers: [ProcessKey: Attribution] = [:]
        for record in tree.processes {
            answers[record.key] = Fixture.resolver.resolve(record.key, in: tree.snapshot, memory: &memory)
        }
        return answers
    }
}

@Suite("Sessions far below launchd")
struct DeepSessionTests {
    @Test func `a tool deep in an agent's session keeps it after its parent exits and it is handed to launchd`() {
        // Ten shells in no session, the agent, 26 shells and a worker: every walk from the 34th process down is
        // cut short above the agent.
        var line = Line()
        line.add(10, .posixShell)
        let agent = line.add(.agent)
        let shell = line.add(26, .posixShell)
        let worker = line.add(.worker)
        var memory = AttributionMemory()

        let first = line.resolveInForkOrder(into: &memory)

        #expect(first[worker]?.session == Fixture.root(agent))
        #expect(first[worker]?.walkEnd == .depthLimitAnchored)
        #expect(memory.session(of: worker) == Fixture.root(agent))
        #expect(memory.count == 28)

        line.tree.remove(shell)
        memory.forget(shell)
        line.tree.reparent(worker, to: Tree.launchd)
        let after = Fixture.resolver.resolve(worker, in: line.tree.snapshot, memory: &memory)

        #expect(after.actor == Fixture.session(agent))
        #expect(after.strength == .remembered)
        #expect(after.enclosing == SessionChain.none)
    }

    @Test func `an agent started deep in another's session keeps the outer one after it is handed to launchd`() {
        // Ten shells in no session, the editor's agent, 25 shells, another agent and a worker. The other agent's
        // own walk is cut short above the editor's agent.
        var line = Line()
        line.add(10, .posixShell)
        let outer = line.add(.editorAgent)
        let shell = line.add(25, .posixShell)
        let inner = line.add(.otherAgent)
        let worker = line.add(.worker)
        var memory = AttributionMemory()
        let session = Fixture.root(inner, FixtureRecognizer.otherAgent)
        let chain = Fixture.inside(Fixture.root(outer, FixtureRecognizer.editorAgent))

        let first = line.resolveInForkOrder(into: &memory)

        #expect(first[inner]?.walkEnd == .depthLimitAnchored)
        #expect(first[inner]?.session == session)
        #expect(first[inner]?.enclosing == chain)

        line.tree.remove(shell)
        memory.forget(shell)
        line.tree.reparent(inner, to: Tree.launchd)
        let innerAfter = Fixture.resolver.resolve(inner, in: line.tree.snapshot, memory: &memory)
        let workerAfter = Fixture.resolver.resolve(worker, in: line.tree.snapshot, memory: &memory)

        #expect(innerAfter.session == session)
        #expect(innerAfter.enclosing == chain)
        #expect(workerAfter.session == session)
        #expect(workerAfter.enclosing == chain)
    }

    @Test(arguments: [32, 33])
    func `a session whose root has more than 32 ancestors in no session is recognized but never remembered`(
        shellsAbove: Int
    ) {
        var line = Line()
        line.add(shellsAbove, .posixShell)
        let agent = line.add(.agent)
        let shell = line.add(3, .posixShell)
        let worker = line.add(.worker)
        var memory = AttributionMemory()
        let isRemembered = shellsAbove <= LineageResolver<FixtureRecognizer>.depthLimit

        let first = line.resolveInForkOrder(into: &memory)

        #expect(first[agent]?.session == Fixture.root(agent))
        #expect(first[worker]?.session == Fixture.root(agent))
        if isRemembered {
            #expect(first[agent]?.enclosing == SessionChain.none)
            #expect(memory.session(of: worker) == Fixture.root(agent))
        } else {
            #expect(first[agent]?.walkEnd == .depthLimit)
            #expect(first[agent]?.enclosing == SessionChain.notKnown)
            #expect(first[worker]?.strength == .incomplete)
            #expect(memory.isEmpty)
        }

        // The worker's parent exits and the worker is handed to launchd.
        line.tree.remove(shell)
        memory.forget(shell)
        line.tree.reparent(worker, to: Tree.launchd)
        let after = Fixture.resolver.resolve(worker, in: line.tree.snapshot, memory: &memory)

        #expect(after.actor == (isRemembered ? Fixture.session(agent) : Fixture.program(.worker)))
    }
}
