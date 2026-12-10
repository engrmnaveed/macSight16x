// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// Ruling J1 of the 06a review's second check: a chain never says complete after the memory may have lost sessions,
// where it may not be. A process the memory knows nothing about may have been in a session the memory dropped, so
// when it joins its parent's session, the chain says it may be incomplete. The policy evaluator and the network
// filter read only the chain (docs/engineering/actors-and-agents.md §2, sessions inside sessions).

/// The review's smallest history, with a memory of three. Q runs agent X; its child P runs agent Y, so Y(P) is inside
/// X(Q). Q is resolved again, then two other agents' roots appear, and P's entry, the one used least recently, is
/// dropped.
struct DroppedInnerRoot {
    var tree = Tree()
    var memory = AttributionMemory(capacity: 3)
    let outer: ProcessKey
    let inner: ProcessKey
    var innerAnswer: Attribution

    init() {
        outer = tree.add(600, at: 10, parent: Tree.launchd, .agent)
        inner = tree.add(601, at: 11, parent: outer, .otherAgent)
        innerAnswer = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)
        _ = Fixture.resolver.resolve(outer, in: tree.snapshot, memory: &memory)
        for index in 0 ..< 2 {
            let other = tree.add(Int32(660 + index), at: Int64(30 + index), parent: Tree.launchd, .editorAgent)
            _ = Fixture.resolver.resolve(other, in: tree.snapshot, memory: &memory)
        }
    }

    mutating func resolve(_ key: ProcessKey) -> Attribution {
        Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
    }
}

@Suite("After the memory may have lost sessions")
struct AfterLostSessionsTests {
    @Test func `a dropped inner root that runs its outer agent's program joins that session, never as complete`() {
        var history = DroppedInnerRoot()
        #expect(history.innerAnswer.enclosing == Fixture.inside(Fixture.root(history.outer)))
        #expect(history.memory.session(of: history.inner) == nil)
        #expect(history.memory.evictions == 1)

        history.tree.exec(history.inner, .agent)
        let joined = history.resolve(history.inner)

        // It may have left Y(P), which the memory dropped, so X(Q)'s chain alone does not bound it.
        #expect(joined.session == Fixture.root(history.outer))
        #expect(joined.enclosing == SessionChain.notKnown)
    }

    @Test func `every later answer that rests on that join says so too, and the session's own chain is unchanged`() {
        var history = DroppedInnerRoot()
        history.tree.exec(history.inner, .agent)
        _ = history.resolve(history.inner)

        let again = history.resolve(history.inner)
        let child = history.tree.add(602, at: 40, parent: history.inner, .curl)
        let childAnswer = history.resolve(child)
        let childAgain = history.resolve(child)
        history.tree.remove(child)
        let childExited = history.resolve(child)
        let outerAnswer = history.resolve(history.outer)

        #expect(again.session == Fixture.root(history.outer))
        #expect(again.enclosing == SessionChain.notKnown)
        #expect(childAnswer.session == Fixture.root(history.outer))
        #expect(childAnswer.enclosing == SessionChain.notKnown)
        #expect(childAgain.enclosing == SessionChain.notKnown)
        #expect(childExited.walkEnd == .notInTable)
        #expect(childExited.session == Fixture.root(history.outer))
        #expect(childExited.enclosing == SessionChain.notKnown)
        #expect(outerAnswer.enclosing == SessionChain.none)
    }

    @Test func `a process that took its parent's session before anything was dropped keeps the chain whole`() {
        // Only a join made after the memory may have lost sessions is in doubt: one made before rests on nothing
        // the memory dropped. Here the process dropped is another agent's root.
        var tree = Tree()
        var memory = AttributionMemory(capacity: 3)
        let other = tree.add(660, at: 5, parent: Tree.launchd, .editorAgent)
        _ = Fixture.resolver.resolve(other, in: tree.snapshot, memory: &memory)
        let agent = tree.add(600, at: 10, parent: Tree.launchd, .agent)
        let tool = tree.add(601, at: 11, parent: agent, .curl)
        _ = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)
        let another = tree.add(661, at: 30, parent: Tree.launchd, .editorAgent)
        _ = Fixture.resolver.resolve(another, in: tree.snapshot, memory: &memory)
        #expect(memory.session(of: other) == nil)
        #expect(memory.mayHaveLostSessions)

        let again = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)

        #expect(again.session == Fixture.root(agent))
        #expect(again.enclosing == SessionChain.none)
    }

    @Test func `one that joined after the drop and comes back to a session it was root of has that session's chain`() {
        // P is root of a session inside Q's, with a tool in it; P runs another agent in its place. P's entry is
        // dropped while the tool's still holds P's first session. P then runs a shell, so it joins Q's session, and
        // then its first agent again: that session's own chain, whole, as for any root that comes back to it.
        var tree = Tree()
        var memory = AttributionMemory(capacity: 5)
        func resolve(_ key: ProcessKey) -> Attribution {
            Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }
        let outer = tree.add(600, at: 10, parent: Tree.launchd, .editorAgent)
        let root = tree.add(601, at: 11, parent: outer, .agent)
        let tool = tree.add(602, at: 12, parent: root, .curl)
        _ = resolve(tool)
        tree.exec(root, .otherAgent)
        _ = resolve(root)
        // The tool exits; until its owner forgets it, its entry still holds P's first session.
        tree.remove(tool)
        _ = resolve(tool)
        _ = resolve(outer)
        for index in 0 ..< 3 {
            _ = resolve(tree.add(Int32(660 + index), at: Int64(30 + index), parent: Tree.launchd, .assistant))
        }
        #expect(memory.session(of: root) == nil)
        _ = resolve(tool)
        tree.exec(root, .zsh)
        let joined = resolve(root)
        #expect(memory.session(of: tool) == Fixture.root(root))

        tree.exec(root, .agent)
        let back = resolve(root)
        let again = resolve(root)

        let outerRoot = Fixture.root(outer, FixtureRecognizer.editorAgent)
        #expect(joined.session == outerRoot)
        #expect(joined.enclosing == SessionChain.notKnown)
        #expect(back.session == Fixture.root(root))
        #expect(back.enclosing == Fixture.inside(outerRoot))
        #expect(again.enclosing == back.enclosing)
    }

    @Test func `a dropped process in no session that takes its responsible process's session says so too`() {
        // A tool in an agent's session, handed to launchd when the agent exits, rests on the memory alone. Once it is
        // dropped, its walk finds no session, and the session of the process the provider holds responsible for it
        // may not be all that bounds it.
        var tree = Tree()
        var memory = AttributionMemory(capacity: 3)
        let responsible = tree.add(650, at: 5, parent: Tree.launchd, .otherAgent)
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let tool = tree.add(701, at: 21, parent: agent, .curl, responsible: responsible)
        let first = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)
        tree.remove(agent)
        memory.forget(agent)
        tree.reparent(tool, to: Tree.launchd)
        _ = Fixture.resolver.resolve(responsible, in: tree.snapshot, memory: &memory)
        for index in 0 ..< 2 {
            let other = tree.add(Int32(660 + index), at: Int64(30 + index), parent: Tree.launchd, .editorAgent)
            _ = Fixture.resolver.resolve(other, in: tree.snapshot, memory: &memory)
        }
        #expect(memory.session(of: tool) == nil)
        #expect(memory.session(of: responsible) != nil)

        let answer = Fixture.resolver.resolve(tool, in: tree.snapshot, memory: &memory)

        #expect(first.session == Fixture.root(agent))
        #expect(answer.session == Fixture.root(responsible, FixtureRecognizer.otherAgent))
        #expect(answer.link == .responsibleProcess(responsible))
        #expect(answer.enclosing == SessionChain.notKnown)
    }
}
