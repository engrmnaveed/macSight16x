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

@Suite("A root that comes back to an agent it ran before")
struct ExecBackToAnAgentTests {
    @Test(arguments: [false, true])
    func `it is that session again, with the chain it started with, whether or not anything else held it`(
        withMember: Bool
    ) {
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: Tree.launchd, .agent)
        if withMember {
            // A member holds the first session, so the memory keeps its chain while the root is away.
            _ = steps.resolve(steps.tree.add(701, at: 21, parent: agent, .curl))
        }
        let first = steps.resolve(agent)

        steps.tree.exec(agent, .pathAgent)
        let away = steps.resolve(agent)
        #expect(steps.memory.chain(of: Fixture.root(agent)) == (withMember ? SessionChain.none : nil))
        steps.tree.exec(agent, .agent)
        let back = steps.resolve(agent)

        #expect(away.enclosing == Fixture.inside(Fixture.root(agent)))
        #expect(back.session == first.session)
        #expect(back.enclosing == SessionChain.none)
    }

    @Test func `coming back to an agent between others leaves out only the sessions started after it`() {
        var steps = Steps()
        let shell = Fixture.terminalShell(in: &steps.tree)
        let outer = steps.tree.add(690, at: 15, parent: shell, .editorAgent)
        let agent = steps.tree.add(700, at: 20, parent: outer, .agent)
        _ = steps.resolve(agent)

        steps.tree.exec(agent, .otherAgent)
        let second = steps.resolve(agent)
        steps.tree.exec(agent, .pathAgent)
        _ = steps.resolve(agent)
        steps.tree.exec(agent, .otherAgent)
        let secondAgain = steps.resolve(agent)

        let outerRoot = Fixture.root(outer, FixtureRecognizer.editorAgent)
        #expect(second.enclosing == Fixture.inside(outerRoot, Fixture.root(agent)))
        #expect(secondAgain.session == second.session)
        #expect(secondAgain.enclosing == second.enclosing)
    }

    @Test func `coming back after more agents than a chain lists drops what was left out with the rest`() {
        // The first session is the outermost. Five more agents in its place push the chain past its limit, so
        // sessions between the outermost and the nearest are counted, not listed. They were all started after
        // the first session, so coming back to it leaves them out with the rest.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory()
        let root = tree.add(700, at: 20, parent: Tree.launchd, NumberedAgents.program(0))
        _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        for number in 1 ... 5 {
            tree.exec(root, NumberedAgents.program(number))
            _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        }
        #expect(memory.chain(of: NumberedAgents.session(root, 5))?.leftOut == 1)

        tree.exec(root, NumberedAgents.program(0))
        let back = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        #expect(back.session == NumberedAgents.session(root, 0))
        #expect(back.enclosing == SessionChain.none)
    }

    @Test(arguments: [false, true])
    func `coming back after the chain left out a session it listed says the chain may be incomplete`(
        withMember: Bool
    ) {
        // Four agents nested in one line, and a fifth inside them, whose chain lists four sessions. Once its root
        // runs another agent in its place, that session's chain has room for only three of them. Coming back,
        // the left-out one cannot be named again, unless the memory still holds the first session's own chain.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory()
        var parent = Tree.launchd
        var outer: [SessionRoot] = []
        for number in 10 ... 13 {
            parent = tree.add(Int32(590 + number), at: Int64(number), parent: parent, NumberedAgents.program(number))
            outer.append(NumberedAgents.session(parent, number))
        }
        let root = tree.add(700, at: 20, parent: parent, NumberedAgents.program(0))
        if withMember {
            _ = resolver.resolve(tree.add(701, at: 21, parent: root, .curl), in: tree.snapshot, memory: &memory)
        }
        let first = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        tree.exec(root, NumberedAgents.program(1))
        let away = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        tree.exec(root, NumberedAgents.program(0))
        let back = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        let session = NumberedAgents.session(root, 0)
        #expect(first.session == session)
        #expect(first.enclosing == Fixture.inside(outer[0], outer[1], outer[2], outer[3]))
        #expect(away.enclosing == Fixture.inside(outer[0], outer[2], outer[3], session, leftOut: 1))
        #expect(back.session == session)
        if withMember {
            #expect(back.enclosing == first.enclosing)
        } else {
            #expect(back.enclosing == SessionChain(
                sessions: [outer[0], outer[2], outer[3]],
                leftOut: 1,
                isComplete: false
            ))
        }
    }
}

/// Recognizes made-up agents by path alone, one for each number: more agents than the fixture registry has, for
/// chains longer than a chain lists.
struct NumberedAgents: SessionRootRecognizer {
    static let folder = "/opt/example/agents/"

    static func program(_ number: Int) -> Program {
        .adHoc(folder + "agent-\(number)", id: "example-agent-\(number)")
    }

    static func session(_ process: ProcessKey, _ number: Int) -> SessionRoot {
        SessionRoot(process: process, agent: AgentKey(rawValue: "agent-\(number)"), rule: .executablePath)
    }

    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard case let .known(path) = process.executablePath, path.untrusted.hasPrefix(Self.folder) else {
            return nil
        }
        return AgentMatch(
            agent: AgentKey(rawValue: String(path.untrusted.dropFirst(Self.folder.count))),
            rule: .executablePath
        )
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
