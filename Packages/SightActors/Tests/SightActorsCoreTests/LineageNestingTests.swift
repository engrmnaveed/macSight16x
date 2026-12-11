// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("Sessions started inside sessions")
struct SessionNestingTests {
    @Test func `a program matched by path alone inside an agent's session carries the session it was started in`() {
        // The agent runs a shell, which replaces itself with an ad hoc program at a path another agent's
        // path rule names, in a folder the person can write to.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        tree.exec(subshell, .pathAgent)
        let curl = tree.add(702, at: 22, parent: subshell, .curl)

        let root = Fixture.resolve(subshell, in: tree)
        let child = Fixture.resolve(curl, in: tree)

        let inner = Fixture.session(subshell, FixtureRecognizer.pathAgent, rule: .executablePath)
        #expect(root.actor == inner)
        #expect(child.actor == inner)
        #expect(root.enclosing == Fixture.inside(Fixture.root(agent)))
        #expect(child.enclosing == Fixture.inside(Fixture.root(agent)))
        #expect(child.enclosing?.sessions.first?.rule == .codeSignature)
    }

    @Test func `an agent started in an agentic editor's terminal is its own session, inside the editor's`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let editorAgent = tree.add(451, at: 9, parent: editor, .editorAgent)
        let shell = tree.add(452, at: 10, parent: editorAgent, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(701, at: 21, parent: agent, .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.enclosing == Fixture.inside(Fixture.root(editorAgent, FixtureRecognizer.editorAgent)))
        #expect(result.link == .ancestor(depth: 1))
    }

    @Test func `an agent run inside its own agent's session is no new session, so it nests nothing`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let inner = tree.add(701, at: 21, parent: outer, .agent)

        let result = Fixture.resolve(inner, in: tree)

        #expect(result.actor == Fixture.session(outer))
        #expect(result.enclosing == SessionChain.none)
    }

    @Test func `sessions nested past the limit keep the outermost and the nearest, and count the rest`() {
        // Two agents alternate, so each starts a session inside the one before.
        var tree = Tree()
        var parent = Tree.launchd
        var roots: [SessionRoot] = []
        for level in 0 ..< 6 {
            let even = level.isMultiple(of: 2)
            parent = tree.add(Int32(700 + level), at: Int64(20 + level), parent: parent, even ? .agent : .otherAgent)
            roots.append(Fixture.root(parent, even ? FixtureRecognizer.exampleAgent : FixtureRecognizer.otherAgent))
        }
        let leaf = tree.add(800, at: 40, parent: parent, .curl)

        let result = Fixture.resolve(leaf, in: tree)

        #expect(SessionChain.limit == 4)
        #expect(result.session == roots[5])
        #expect(result.enclosing == Fixture.inside(roots[0], roots[2], roots[3], roots[4], leftOut: 1))
    }

    @Test func `a new session carries the session the process was in, before its parent's`() {
        // A member of one session is reported under a process of another session, then runs a third agent.
        var tree = Tree()
        let first = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let second = tree.add(710, at: 21, parent: Tree.launchd, .otherAgent)
        let member = tree.add(701, at: 22, parent: first, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        tree.reparent(member, to: second)
        tree.exec(member, .editorAgent)
        let result = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(member, FixtureRecognizer.editorAgent))
        #expect(result.enclosing == Fixture.inside(Fixture.root(first)))
    }

    @Test func `an inner session's chain is complete only when the outer session's is`() {
        // The outer agent's parent is not known, so neither is what lies above it.
        var tree = Tree()
        let outer = tree.add(700, at: 20, parent: .unknown(.notReported), .agent)
        let inner = tree.add(701, at: 21, parent: outer, .otherAgent)

        let result = Fixture.resolve(inner, in: tree)

        #expect(result.enclosing == SessionChain(sessions: [Fixture.root(outer)], leftOut: 0, isComplete: false))
    }

    @Test func `a member found through a remembered parent that is gone carries its session's chain`() {
        var tree = Tree()
        let outer = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let inner = tree.add(701, at: 21, parent: outer, .otherAgent)
        let shell = tree.add(702, at: 22, parent: inner, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(shell, in: tree.snapshot, memory: &memory)
        // A child of the shell is first seen after the shell has gone from the table.
        let child = tree.add(703, at: 23, parent: shell, .worker)
        tree.remove(shell)

        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.walkEnd == .remembered)
        #expect(result.session == Fixture.root(inner, FixtureRecognizer.otherAgent))
        #expect(result.enclosing == Fixture.inside(Fixture.root(outer)))
    }

    @Test func `a chain survives coding, including whether it is complete`() throws {
        let chain = SessionChain(
            sessions: [Fixture.root(Tree.key(700, at: 20))],
            leftOut: 2,
            isComplete: false
        )

        #expect(try Coding.throughJSON(chain) == chain)
        #expect(try Coding.throughPropertyList(chain) == chain)
    }
}

@Suite("One session, one value")
struct SessionIdentityTests {
    @Test func `a session is its root, agent and kind of rule, and nothing else`() {
        let process = Tree.key(700, at: 20)

        #expect(Fixture.root(process) == Fixture.root(process))
        #expect(Fixture.root(process) != Fixture.root(process, rule: .executablePath))
        #expect(Fixture.root(process) != Fixture.root(process, FixtureRecognizer.otherAgent))
    }

    @Test func `a root that replaces its agent and comes back is one session, never inside itself`() {
        var tree = Tree()
        let root = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let member = tree.add(701, at: 21, parent: root, .curl)
        var memory = AttributionMemory()
        let first = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        tree.exec(root, .otherAgent)
        let away = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)
        tree.exec(root, .agent)
        let back = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)
        let newMember = tree.add(702, at: 30, parent: root, .curl)
        let second = Fixture.resolver.resolve(newMember, in: tree.snapshot, memory: &memory)
        let oldMember = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        // Away, it keeps the session it replaced (decision #60 b); back, it is that session, inside nothing.
        #expect(away.enclosing == Fixture.inside(Fixture.root(root)))
        #expect(back.session == first.session)
        #expect(back.enclosing == SessionChain.none)
        #expect(oldMember.session == second.session)
        #expect(oldMember.enclosing == second.enclosing)
        #expect(second.enclosing == SessionChain.none)
    }

    /// An agent runs a shell that replaces itself with the path-recognized agent. Returns the table, the outer
    /// agent, the inner root and a memory that saw the inner root while the outer agent ran.
    struct Inner {
        var tree = Tree()
        var agent: ProcessKey
        var inner: ProcessKey
        var memory: AttributionMemory

        init(capacity: Int) {
            memory = AttributionMemory(capacity: capacity)
            agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
            inner = tree.add(701, at: 21, parent: agent, .posixShell)
            tree.exec(inner, .pathAgent)
            _ = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)
        }

        /// Starts processes in another, unrelated session until the memory has dropped `count` of its own.
        mutating func crowd(dropping count: Int) {
            let other = tree.add(800, at: 40, parent: Tree.launchd, .otherAgent)
            let before = memory.evictions
            var pid: Int32 = 810
            while memory.evictions - before < count {
                let key = tree.add(pid, at: Int64(pid - 760), parent: other, .posixShell)
                _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
                pid += 1
            }
        }
    }

    @Test func `after the inner root's entry is dropped, a member still holding the session keeps its chain`() {
        var fixture = Inner(capacity: 6)
        let oldChild = fixture.tree.add(702, at: 30, parent: fixture.inner, .curl)
        let oldAnswer = Fixture.resolver.resolve(oldChild, in: fixture.tree.snapshot, memory: &fixture.memory)
        // The outer root exits and is forgotten; the inner root is handed to launchd; the old child exits.
        fixture.tree.remove(fixture.agent, oldChild)
        fixture.memory.forget(fixture.agent)
        fixture.tree.reparent(fixture.inner, to: Tree.launchd)
        // Drop the inner root's own entry, the oldest, while the old child's entry still holds the session.
        fixture.crowd(dropping: 1)
        #expect(fixture.memory.session(of: fixture.inner) == nil)
        #expect(fixture.memory.session(of: oldChild) != nil)

        let oldAgain = Fixture.resolver.resolve(oldChild, in: fixture.tree.snapshot, memory: &fixture.memory)
        let innerAgain = Fixture.resolver.resolve(fixture.inner, in: fixture.tree.snapshot, memory: &fixture.memory)
        let newChild = fixture.tree.add(703, at: 60, parent: fixture.inner, .curl)
        let newAnswer = Fixture.resolver.resolve(newChild, in: fixture.tree.snapshot, memory: &fixture.memory)

        #expect(innerAgain.session == oldAnswer.session)
        #expect(innerAgain.enclosing == Fixture.inside(Fixture.root(fixture.agent)))
        #expect(oldAgain.enclosing == innerAgain.enclosing)
        // A member that joins after the drop may have been in a session the memory dropped (ruling J1): it names
        // the same sessions, and says the chain may be incomplete.
        #expect(newAnswer.session == oldAnswer.session)
        #expect(newAnswer.enclosing == SessionChain(
            sessions: [Fixture.root(fixture.agent)],
            leftOut: 0,
            isComplete: false
        ))
    }

    @Test func `once the memory has dropped anything, a session that seems to be inside none says it is not known`() {
        var tree = Tree()
        let first = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let second = tree.add(710, at: 21, parent: Tree.launchd, .otherAgent)
        let third = tree.add(720, at: 22, parent: Tree.launchd, .editorAgent)
        var memory = AttributionMemory(capacity: 1)
        let before = Fixture.resolver.resolve(first, in: tree.snapshot, memory: &memory)
        // Remembering the second session drops the first.
        _ = Fixture.resolver.resolve(second, in: tree.snapshot, memory: &memory)

        let after = Fixture.resolver.resolve(third, in: tree.snapshot, memory: &memory)

        #expect(before.enclosing == SessionChain.none)
        #expect(memory.mayHaveLostSessions)
        #expect(after.enclosing == SessionChain.notKnown)
    }

    @Test func `after a change of registry file, a chain built afresh lists what is left and says it may be incomplete`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let shell = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(shell, in: tree.snapshot, memory: &memory)
        memory.noteRegistryChange()
        let inner = tree.add(702, at: 22, parent: shell, .otherAgent)

        let result = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)

        #expect(memory.mayHaveLostSessions)
        #expect(result.enclosing?.sessions == [Fixture.root(agent)])
        #expect(result.enclosing?.isComplete == false)
    }

    @Test func `a chain dropped with every process in its session is not known, never shown as empty`() {
        // The provider keeps each parent as first seen, so the inner root still names the exited outer agent.
        var fixture = Inner(capacity: 4)
        fixture.tree.remove(fixture.agent)
        fixture.memory.forget(fixture.agent)
        fixture.crowd(dropping: 1)
        #expect(fixture.memory.session(of: fixture.inner) == nil)

        let again = Fixture.resolver.resolve(fixture.inner, in: fixture.tree.snapshot, memory: &fixture.memory)

        #expect(again.session == Fixture.root(fixture.inner, FixtureRecognizer.pathAgent, rule: .executablePath))
        #expect(again.walkEnd == .parentGone)
        #expect(again.enclosing == SessionChain.notKnown)
    }
}
