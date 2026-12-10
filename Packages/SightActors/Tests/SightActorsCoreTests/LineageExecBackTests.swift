// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// A session's root that comes back to an agent it ran before (docs/engineering/actors-and-agents.md §2,
// sessions inside sessions; review H2): it is that session again, with the chain it was first given.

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
        // The memory keeps the chain of a session its root was in for as long as the root is remembered (H2).
        #expect(steps.memory.chain(of: Fixture.root(agent)) == SessionChain.none)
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
    func `coming back after the chain left out a session it listed gives the chain it was first given`(
        withMember: Bool
    ) {
        // Four agents nested in one line, and a fifth inside them, whose chain lists four sessions. Once its root
        // runs another agent in its place, that session's chain has room for only three of them. Coming back, the
        // memory still holds the first session's own chain for its root, whether or not a member holds it (H2).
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
        #expect(back.enclosing == first.enclosing)
    }

    @Test func `re-entering a session gives the chain it was first given, wherever the root went in between`() {
        // The review's smallest history for B2: A, B, C, A, C. C's second life is inside A and B, as its first.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory()
        let root = tree.add(700, at: 20, parent: Tree.launchd, NumberedAgents.program(0))
        var answers: [Attribution] = []
        for number in [0, 1, 2, 0, 2] {
            tree.exec(root, NumberedAgents.program(number))
            answers.append(resolver.resolve(root, in: tree.snapshot, memory: &memory))
        }

        let first = NumberedAgents.session(root, 0)
        let second = NumberedAgents.session(root, 1)
        #expect(answers[2].enclosing == Fixture.inside(first, second))
        #expect(answers[3].enclosing == SessionChain.none)
        #expect(answers[4].session == answers[2].session)
        #expect(answers[4].enclosing == answers[2].enclosing)
    }

    @Test func `coming back to a session whose chain was not known still says not known`() {
        // The review's test for its surviving mutation M05.
        var steps = Steps()
        let agent = steps.tree.add(700, at: 20, parent: .unknown(.notReported), .agent)
        _ = steps.resolve(agent)
        steps.tree.exec(agent, .pathAgent)
        _ = steps.resolve(agent)
        steps.tree.exec(agent, .agent)

        let back = steps.resolve(agent)

        #expect(back.enclosing == SessionChain.notKnown)
    }

    @Test func `coming back to a session just inside the outermost after sessions were left out gives its chain`() {
        // The review's test for its surviving mutation M04, restated for H2: the memory holds the chain the session
        // was first given, so coming back names it whole.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory()
        var parent = Tree.launchd
        var outer: [SessionRoot] = []
        for number in 10 ... 12 {
            parent = tree.add(Int32(590 + number), at: Int64(number), parent: parent, NumberedAgents.program(number))
            outer.append(NumberedAgents.session(parent, number))
            _ = resolver.resolve(parent, in: tree.snapshot, memory: &memory)
        }
        let root = tree.add(700, at: 20, parent: parent, NumberedAgents.program(0))
        let first = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        for number in 1 ... 3 {
            tree.exec(root, NumberedAgents.program(number))
            _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        }
        tree.exec(root, NumberedAgents.program(0))

        let back = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        #expect(first.enclosing == Fixture.inside(outer[0], outer[1], outer[2]))
        #expect(back.enclosing == first.enclosing)
    }

    @Test func `once the memory let go of a chain it kept for a root, coming back says the chain may be incomplete`() {
        // A memory of two keeps at most two chains for roots that no remembered process is in. The root runs four
        // agents in turn, so the third session's chain is let go when the root leaves it; coming back to it lists
        // what lies outside it and says the list may be incomplete.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory(capacity: 2)
        let root = tree.add(700, at: 20, parent: Tree.launchd, NumberedAgents.program(0))
        var answers: [Attribution] = []
        for number in [0, 1, 2, 3] {
            tree.exec(root, NumberedAgents.program(number))
            answers.append(resolver.resolve(root, in: tree.snapshot, memory: &memory))
        }
        #expect(memory.chain(of: NumberedAgents.session(root, 1)) != nil)
        #expect(memory.chain(of: NumberedAgents.session(root, 2)) == nil)
        #expect(memory.mayHaveLostSessions)
        tree.exec(root, NumberedAgents.program(2))

        let back = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        let first = NumberedAgents.session(root, 0)
        let second = NumberedAgents.session(root, 1)
        #expect(answers[2].enclosing == Fixture.inside(first, second))
        #expect(answers[3].enclosing == Fixture.inside(first, second, NumberedAgents.session(root, 2)))
        #expect(back.session == answers[2].session)
        #expect(back.enclosing == SessionChain(sessions: [first, second], leftOut: 0, isComplete: false))
    }

    @Test func `a chain rebuilt for a session that was let go keeps the count of what was left out before it`() {
        // In a memory of two, a root runs six agents in turn. From the third on, each session's chain is let go when
        // the root leaves it, and the sixth's chain leaves one session out. Coming back to the fifth rebuilds its
        // chain from the sixth's: what lies outside the fifth there, the count of the one left out included
        // (review mutation N18).
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory(capacity: 2)
        let root = tree.add(700, at: 20, parent: Tree.launchd, NumberedAgents.program(0))
        var sixth: Attribution?
        for number in 0 ... 5 {
            tree.exec(root, NumberedAgents.program(number))
            sixth = resolver.resolve(root, in: tree.snapshot, memory: &memory)
        }
        #expect(memory.chain(of: NumberedAgents.session(root, 4)) == nil)
        tree.exec(root, NumberedAgents.program(4))

        let back = resolver.resolve(root, in: tree.snapshot, memory: &memory)

        let sessions = (0 ... 4).map { NumberedAgents.session(root, $0) }
        let outside = [sessions[0], sessions[2], sessions[3]]
        #expect(sixth?.enclosing == SessionChain(sessions: outside + [sessions[4]], leftOut: 1, isComplete: false))
        #expect(back.session == sessions[4])
        #expect(back.enclosing == SessionChain(sessions: outside, leftOut: 1, isComplete: false))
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
