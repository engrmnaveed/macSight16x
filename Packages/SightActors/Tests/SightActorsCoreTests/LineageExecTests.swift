// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// A session's root that replaces its program with another agent's (docs/engineering/actors-and-agents.md §2,
// sessions inside sessions; decision #60 b). A process never leaves the session it was in by replacing its
// program, so the new session's chain keeps the session it replaced.

/// A table and a memory that are resolved step by step, as an owner that resolves processes as they appear does.
struct Steps {
    var tree = Tree()
    var memory = AttributionMemory()

    mutating func resolve(_ key: ProcessKey) -> Attribution {
        Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
    }
}

@Suite("A root that replaces its program with another agent's")
struct ExecIntoAnotherAgentTests {
    @Test func `an agent that runs a file placed at another agent's path rule in its place keeps its session`() {
        // The exact case: an agent recognized by its signature, started from the person's terminal, replaces its
        // program with a file at the path another agent's rule names. Before, the new session was inside none.
        var steps = Steps()
        let shell = Fixture.terminalShell(in: &steps.tree)
        let agent = steps.tree.add(700, at: 20, parent: shell, .agent)
        let before = steps.resolve(agent)

        steps.tree.exec(agent, .pathAgent)
        let after = steps.resolve(agent)
        let child = steps.tree.add(701, at: 21, parent: agent, .curl)
        let childAnswer = steps.resolve(child)

        let left = Fixture.root(agent)
        #expect(before.session == left)
        #expect(before.enclosing == SessionChain.none)
        #expect(after.session == Fixture.root(agent, FixtureRecognizer.pathAgent, rule: .executablePath))
        #expect(after.enclosing == Fixture.inside(left))
        #expect(childAnswer.session == after.session)
        #expect(childAnswer.enclosing == Fixture.inside(left))
    }

    @Test func `the new session keeps the replaced one and everything that one was started inside`() {
        // The signature agent runs in an agentic editor's terminal, so its session is inside the editor agent's.
        var steps = Steps()
        let editor = steps.tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let editorAgent = steps.tree.add(451, at: 9, parent: editor, .editorAgent)
        let shell = steps.tree.add(452, at: 10, parent: editorAgent, .zsh)
        let agent = steps.tree.add(700, at: 20, parent: shell, .agent)
        let before = steps.resolve(agent)

        steps.tree.exec(agent, .pathAgent)
        let after = steps.resolve(agent)

        let outer = Fixture.root(editorAgent, FixtureRecognizer.editorAgent)
        #expect(before.enclosing == Fixture.inside(outer))
        #expect(after.enclosing == Fixture.inside(outer, Fixture.root(agent)))
    }

    @Test func `a replaced session whose chain is not known passes that on, and is still kept`() {
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: .unknown(.notReported), .agent)
        _ = steps.resolve(agent)

        steps.tree.exec(agent, .pathAgent)
        let after = steps.resolve(agent)

        #expect(after.enclosing == SessionChain(sessions: [Fixture.root(agent)], leftOut: 0, isComplete: false))
    }

    @Test func `the chain keeps every session the root replaced, in the order it ran them`() {
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: Tree.launchd, .agent)
        _ = steps.resolve(agent)

        steps.tree.exec(agent, .otherAgent)
        _ = steps.resolve(agent)
        steps.tree.exec(agent, .pathAgent)
        let third = steps.resolve(agent)

        #expect(third.enclosing == Fixture.inside(
            Fixture.root(agent),
            Fixture.root(agent, FixtureRecognizer.otherAgent)
        ))
    }

    @Test func `a member that runs one agent and then another in its place keeps both sessions it was in`() {
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let member = steps.tree.add(701, at: 21, parent: agent, .posixShell)
        _ = steps.resolve(member)

        steps.tree.exec(member, .otherAgent)
        _ = steps.resolve(member)
        steps.tree.exec(member, .pathAgent)
        let after = steps.resolve(member)

        #expect(after.session == Fixture.root(member, FixtureRecognizer.pathAgent, rule: .executablePath))
        #expect(after.enclosing == Fixture.inside(
            Fixture.root(agent),
            Fixture.root(member, FixtureRecognizer.otherAgent)
        ))
    }
}

@Suite("A process with a session of its own runs its parent's agent in its place")
struct ExecIntoTheParentsAgentTests {
    // Decision H1 of the 06a review: a process that remembers a session of its own never joins another session by
    // `exec`. It starts a session of the agent it now runs, whose chain keeps what it was in, exactly as a child
    // it started running that agent would be.

    @Test func `an inner agent that runs its outer agent's program is a new session inside both`() {
        // The review's smallest history: Q runs X; its child P runs Y; P replaces its program with X's.
        var steps = Steps()
        let outer = steps.tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let inner = steps.tree.add(700, at: 20, parent: outer, .otherAgent)
        let before = steps.resolve(inner)

        steps.tree.exec(inner, .agent)
        let after = steps.resolve(inner)
        let child = steps.tree.add(701, at: 21, parent: inner, .curl)
        let childAnswer = steps.resolve(child)

        let outerRoot = Fixture.root(outer)
        let innerRoot = Fixture.root(inner, FixtureRecognizer.otherAgent)
        #expect(before.enclosing == Fixture.inside(outerRoot))
        #expect(after.session == Fixture.root(inner))
        #expect(after.link == .itself)
        #expect(after.enclosing == Fixture.inside(outerRoot, innerRoot))
        #expect(childAnswer.session == Fixture.root(inner))
        #expect(childAnswer.enclosing == Fixture.inside(outerRoot, innerRoot))
    }

    @Test func `it gets the chain a child it started running that agent would get`() {
        var byExec = Steps()
        let outer = byExec.tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let inner = byExec.tree.add(700, at: 20, parent: outer, .otherAgent)
        _ = byExec.resolve(inner)
        var byChild = byExec
        let child = byChild.tree.add(701, at: 21, parent: inner, .agent)

        byExec.tree.exec(inner, .agent)
        let execAnswer = byExec.resolve(inner)
        let childAnswer = byChild.resolve(child)

        #expect(execAnswer.enclosing == childAnswer.enclosing)
        #expect(execAnswer.session?.agent == childAnswer.session?.agent)
    }

    @Test func `through a shell in the outer session, the inner agent still keeps both`() {
        var steps = Steps()
        let outer = steps.tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let shell = steps.tree.add(601, at: 11, parent: outer, .zsh)
        _ = steps.resolve(shell)
        let inner = steps.tree.add(700, at: 20, parent: shell, .otherAgent)
        _ = steps.resolve(inner)

        steps.tree.exec(inner, .agent)
        let after = steps.resolve(inner)

        #expect(after.session == Fixture.root(inner))
        #expect(after.enclosing == Fixture.inside(
            Fixture.root(outer),
            Fixture.root(inner, FixtureRecognizer.otherAgent)
        ))
    }

    @Test func `a path-rule agent that runs its outer agent's program keeps its own session in the chain`() {
        var steps = Steps()
        let outer = steps.tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let inner = steps.tree.add(700, at: 20, parent: outer, .pathAgent)
        _ = steps.resolve(inner)

        steps.tree.exec(inner, .agent)
        let after = steps.resolve(inner)

        let pathRoot = Fixture.root(inner, FixtureRecognizer.pathAgent, rule: .executablePath)
        #expect(after.session == Fixture.root(inner))
        #expect(after.enclosing == Fixture.inside(Fixture.root(outer), pathRoot))
    }

    @Test func `when the parent changed agent too, the process joins neither and keeps its own session`() {
        var steps = Steps()
        let parent = steps.tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let inner = steps.tree.add(700, at: 20, parent: parent, .pathAgent)
        _ = steps.resolve(inner)
        steps.tree.exec(parent, .otherAgent)
        _ = steps.resolve(parent)

        steps.tree.exec(inner, .otherAgent)
        let after = steps.resolve(inner)

        let pathRoot = Fixture.root(inner, FixtureRecognizer.pathAgent, rule: .executablePath)
        #expect(after.session == Fixture.root(inner, FixtureRecognizer.otherAgent))
        #expect(after.enclosing == Fixture.inside(Fixture.root(parent), pathRoot))
    }

    @Test func `a cut walk anchored at such a process decides it as a walk from the process would`() {
        // An agent; its child runs another agent, with 32 shells below it, all resolved as they start. The child
        // then runs the first agent's program in its place. The deepest shell's walk is cut at the child, so it
        // decides the child without reading its parent. Since the child has a session of its own, it never joins
        // its parent's, so the order of resolving no longer counts one session as two.
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let child = tree.add(701, at: 21, parent: agent, .otherAgent)
        var parent = child
        for depth in 1 ... 32 {
            parent = tree.add(Int32(1000 + depth), at: Int64(30 + depth), parent: parent, .posixShell)
        }
        let leaf = parent
        var memory = AttributionMemory()
        for record in tree.processes {
            _ = Fixture.resolver.resolve(record.key, in: tree.snapshot, memory: &memory)
        }
        tree.exec(child, .agent)
        var leafFirst = memory
        var childFirst = memory

        let viaLeaf = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &leafFirst)
        let childAfterLeaf = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &leafFirst)
        let childAlone = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &childFirst)
        let leafAfterChild = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &childFirst)

        #expect(viaLeaf.walkEnd == .depthLimitAnchored)
        #expect(childAlone.session == Fixture.root(child))
        #expect(childAfterLeaf.session == childAlone.session)
        #expect(childAfterLeaf.enclosing == childAlone.enclosing)
        #expect(viaLeaf.session == leafAfterChild.session)
        #expect(leafFirst.entries == childFirst.entries)
    }

    @Test func `a process first seen running its parent's agent still joins its parent's session`() {
        // Nothing is remembered for it, so it is a member: a child seen between fork and exec, or a copy.
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let copy = steps.tree.add(701, at: 21, parent: agent, .agent)

        let answer = steps.resolve(copy)

        #expect(answer.session == Fixture.root(agent))
        #expect(answer.link == .ancestor(depth: 1))
    }
}

@Suite("What the memory never saw")
struct ExecBeforeFirstSightTests {
    @Test func `a root first resolved after it replaced its program cannot carry the session it was in`() {
        // The stated limit: the chain keeps a replaced session only if the memory saw the process in it. So the
        // owner resolves processes as they appear (M2-01, M2-06).
        var steps = Steps()
        let shell = Fixture.terminalShell(in: &steps.tree)
        let agent = steps.tree.add(700, at: 20, parent: shell, .agent)

        steps.tree.exec(agent, .pathAgent)
        let after = steps.resolve(agent)

        #expect(after.session == Fixture.root(agent, FixtureRecognizer.pathAgent, rule: .executablePath))
        #expect(after.enclosing == SessionChain.none)
    }
}
