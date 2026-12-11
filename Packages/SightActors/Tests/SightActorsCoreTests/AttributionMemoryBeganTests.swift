// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

// Review H3: a memory never claims what it could not have seen. It records when it began, and a chain built for a
// session whose root started no later than that says it may be incomplete: the root may have run another agent in
// its place before the memory saw it, as after a restart.

/// A moment some whole seconds after the fixtures' boot.
func afterBoot(_ second: Int64) -> Date {
    Tree.key(1, at: second).startDate
}

@Suite("When a memory began")
struct MemoryBeganTests {
    @Test func `a fresh memory over running processes says chains of roots older than it may be incomplete`() {
        // The person's terminal, an agent started at 20 s with an agent inside it started at 30 s, and a memory made
        // at 25 s, between them, as after Sight restarts. Then a new agent starts at 40 s in the same terminal.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let inner = tree.add(710, at: 30, parent: outer, .otherAgent)
        var memory = AttributionMemory(began: afterBoot(25))
        let outerAnswer = Fixture.resolver.resolve(outer, in: tree.snapshot, memory: &memory)
        let innerAnswer = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)
        let later = tree.add(720, at: 40, parent: shell, .otherAgent)

        let laterAnswer = Fixture.resolver.resolve(later, in: tree.snapshot, memory: &memory)

        #expect(outerAnswer.session == Fixture.root(outer))
        #expect(outerAnswer.enclosing == SessionChain.notKnown)
        #expect(innerAnswer.enclosing == SessionChain(sessions: [Fixture.root(outer)], leftOut: 0, isComplete: false))
        #expect(laterAnswer.enclosing == SessionChain.none)
        #expect(!memory.mayHaveLostSessions)
    }

    @Test func `a root first resolved after its exec, by a memory made after it started, claims no whole chain`() {
        // The agent ran a file at another agent's path rule in its place before the memory was made.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        tree.exec(agent, .pathAgent)
        var memory = AttributionMemory(began: afterBoot(25))

        let answer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        #expect(answer.session == Fixture.root(agent, FixtureRecognizer.pathAgent, rule: .executablePath))
        #expect(answer.enclosing == SessionChain.notKnown)
    }

    @Test func `a root that started at the very moment the memory began counts as started before it`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var atStart = AttributionMemory(began: afterBoot(20))
        var justBefore =
            AttributionMemory(began: Date(timeIntervalSince1970: afterBoot(20).timeIntervalSince1970 - 0.000_002))

        let atStartAnswer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &atStart)
        let justBeforeAnswer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &justBefore)

        #expect(atStartAnswer.enclosing == SessionChain.notKnown)
        #expect(justBeforeAnswer.enclosing == SessionChain.none)
    }

    @Test func `a memory begun part-way into a microsecond counts a root started at the next one as before it`() {
        // Start times are whole microseconds. `began` is rounded up to the next one, the stricter reading, so a root
        // that started at that microsecond counts as started no later than the memory began (review mutation N14).
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let start = afterBoot(20).timeIntervalSince1970
        let began = Date(timeIntervalSince1970: start - 0.000_000_5)
        #expect(began < afterBoot(20))
        #expect(began > Date(timeIntervalSince1970: start - 0.000_001))
        var memory = AttributionMemory(began: began)

        let answer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        #expect(answer.enclosing == SessionChain.notKnown)
    }

    @Test func `only the root's start counts: a session newer than the memory, under an older shell, is whole`() {
        // The chain is the session's, decided by its root. A shell that started before the memory began, in no
        // session, is taken as the table shows it.
        var tree = Tree()
        let shell = tree.add(600, at: 10, parent: Tree.launchd, .zsh)
        let agent = tree.add(700, at: 30, parent: shell, .agent)
        let member = tree.add(701, at: 31, parent: agent, .curl)
        var memory = AttributionMemory(began: afterBoot(20))

        let answer = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        #expect(answer.session == Fixture.root(agent))
        #expect(answer.enclosing == SessionChain.none)
    }

    @Test func `a memory keeps when it began through a change of registry file`() {
        var memory = AttributionMemory(capacity: 4, began: afterBoot(25))

        memory.noteRegistryChange()

        #expect(memory.began == afterBoot(25))
        #expect(memory.capacity == 4)
    }

    @Test func `a memory made anew to start again says what it never saw may be incomplete`() {
        // An owner that starts again makes a new memory, with when it starts again: a root that started earlier may
        // have been in a session the new memory never saw.
        var tree = Tree()
        let outer = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let inner = tree.add(701, at: 21, parent: outer, .otherAgent)
        var memory = AttributionMemory()
        let first = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)
        #expect(first.enclosing == Fixture.inside(Fixture.root(outer)))
        tree.remove(outer)
        tree.reparent(inner, to: Tree.launchd)

        var again = AttributionMemory(began: afterBoot(30))
        let answer = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &again)

        #expect(answer.session == first.session)
        #expect(answer.enclosing == SessionChain.notKnown)
        #expect(again.chains.count == 1)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, -.greatestFiniteMagnitude])
    func `a moment out of range makes no memory fail, and only one far in the past trusts a chain`(seconds: Double) {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var memory = AttributionMemory(began: Date(timeIntervalSince1970: seconds))

        let answer = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        let trusts = seconds == -.infinity || seconds == -.greatestFiniteMagnitude
        #expect(answer.enclosing == (trusts ? SessionChain.none : SessionChain.notKnown))
    }
}
