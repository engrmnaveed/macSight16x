// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// An agent under launchd with children, each resolved in turn into one memory.
struct FilledMemory {
    var tree = Tree()
    var agent: ProcessKey
    var keys: [ProcessKey] = []
    var memory: AttributionMemory

    init(capacity: Int, children: Int) {
        agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        memory = AttributionMemory(capacity: capacity)
        for index in 0 ..< children {
            let key = tree.add(Int32(800 + index), at: Int64(30 + index), parent: agent, .curl)
            keys.append(key)
            _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }
    }

    /// Resolves a process in the table as it stands now.
    mutating func resolve(_ key: ProcessKey) -> Attribution {
        Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
    }
}

struct AttributionMemoryTests {
    @Test func `a new memory is empty and holds the default number of processes`() {
        let memory = AttributionMemory()
        #expect(AttributionMemory.defaultCapacity == 2048)
        #expect(memory.capacity == AttributionMemory.defaultCapacity)
        #expect(memory.isEmpty)
        #expect(memory.evictions == 0)
    }

    @Test func `it never holds more than its capacity, and counts what it had to drop`() {
        let memory = FilledMemory(capacity: 4, children: 6).memory

        #expect(memory.count == 4)
        #expect(memory.evictions == 3)
    }

    @Test func `the process used least recently is the one dropped`() {
        var filled = FilledMemory(capacity: 3, children: 2)
        // Holds the agent and both children. Use the first child again, then add a third.
        _ = filled.resolve(filled.keys[0])
        let third = filled.tree.add(900, at: 60, parent: Tree.launchd, .agent)
        _ = filled.resolve(third)

        #expect(filled.memory.session(of: filled.keys[1]) == nil)
        #expect(filled.memory.session(of: filled.keys[0]) != nil)
        #expect(filled.memory.session(of: filled.agent) != nil)
        #expect(filled.memory.evictions == 1)
    }

    @Test func `a dropped process that has lost its parent says its lineage is incomplete`() {
        var filled = FilledMemory(capacity: 2, children: 2)
        #expect(filled.memory.session(of: filled.keys[0]) == nil)

        // The agent exits: gone from the table, and forgotten, as the memory's owner may do on an exit.
        filled.tree.remove(filled.agent)
        filled.memory.forget(filled.agent)
        let result = filled.resolve(filled.keys[0])

        #expect(result.actor == Fixture.program(.curl))
        #expect(result.walkEnd == .parentGone)
        #expect(result.strength == .incomplete)
    }

    @Test func `forgetting a process that exited frees its place without counting an eviction`() {
        var filled = FilledMemory(capacity: 8, children: 3)
        let before = filled.memory.count

        filled.memory.forget(filled.keys[1])

        #expect(filled.memory.count == before - 1)
        #expect(filled.memory.session(of: filled.keys[1]) == nil)
        #expect(filled.memory.evictions == 0)
    }

    @Test func `removing everything leaves an empty memory of the same capacity`() {
        var memory = FilledMemory(capacity: 8, children: 3).memory

        memory.removeAll()

        #expect(memory.isEmpty)
        #expect(memory.capacity == 8)
        #expect(memory.entries.isEmpty)
    }

    @Test func `a capacity below one is raised to one`() {
        #expect(AttributionMemory(capacity: 0).capacity == 1)
        #expect(AttributionMemory(capacity: -5).capacity == 1)
    }
}

@Suite("The order of use after forgetting")
struct ForgettingOrderTests {
    @Test func `forgetting one process keeps the order of use for the others`() {
        var filled = FilledMemory(capacity: 4, children: 3)
        // Least recently used first: the first child, the second, the agent, the third.
        filled.memory.forget(filled.keys[0])

        let first = filled.tree.add(900, at: 60, parent: Tree.launchd, .agent)
        _ = filled.resolve(first)
        #expect(filled.memory.evictions == 0)
        let second = filled.tree.add(901, at: 61, parent: Tree.launchd, .agent)
        _ = filled.resolve(second)

        #expect(filled.memory.evictions == 1)
        #expect(filled.memory.session(of: filled.keys[1]) == nil)
        #expect(filled.memory.session(of: filled.keys[2]) != nil)
        #expect(filled.memory.session(of: filled.agent) != nil)
        #expect(filled.memory.session(of: first) != nil)
        #expect(filled.memory.session(of: second) != nil)
    }

    @Test func `after a process in the middle is forgotten, the rest are still dropped oldest first`() {
        var filled = FilledMemory(capacity: 4, children: 3)
        // Least recently used first: the first child, the second, the agent, the third. Forget the second.
        filled.memory.forget(filled.keys[1])

        var added: [ProcessKey] = []
        for pid in Int32(900) ..< 904 {
            let key = filled.tree.add(pid, at: Int64(pid - 840), parent: Tree.launchd, .agent)
            added.append(key)
            _ = filled.resolve(key)
        }

        // The first child, the agent and the third child were dropped in that order; the new four remain.
        #expect(filled.memory.evictions == 3)
        #expect(Set(filled.memory.entries.keys) == Set(added))
    }

    @Test func `forgetting every process one by one leaves room for as many again`() {
        var filled = FilledMemory(capacity: 4, children: 3)
        for key in filled.keys.reversed() + [filled.agent] {
            filled.memory.forget(key)
        }
        #expect(filled.memory.isEmpty)

        for pid in Int32(900) ..< 904 {
            let key = filled.tree.add(pid, at: Int64(pid - 840), parent: Tree.launchd, .agent)
            _ = filled.resolve(key)
        }

        #expect(filled.memory.count == 4)
        #expect(filled.memory.evictions == 0)
    }
}

@Suite("The chains the memory holds")
struct HeldChainTests {
    /// Whether the memory holds a chain for every session its remembered processes are in, and otherwise only for
    /// sessions whose root process it still remembers (review H2).
    static func holdsOnlyWhatEntriesNeed(_ memory: AttributionMemory) -> Bool {
        let entries = memory.entries
        let inUse = Set(entries.values)
        return inUse.isSubset(of: memory.chains.keys)
            && memory.chains.keys.allSatisfy { inUse.contains($0) || entries[$0.process] != nil }
    }

    @Test func `a chain is kept for its root after the root moves to another session, until the root is forgotten`() {
        var tree = Tree()
        let root = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)

        tree.exec(root, .otherAgent)
        let moved = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)

        #expect(moved.session == Fixture.root(root, FixtureRecognizer.otherAgent))
        #expect(memory.chain(of: Fixture.root(root)) == SessionChain.none)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))

        memory.forget(root)

        #expect(memory.chains.isEmpty)
    }

    @Test func `a chain kept for its root is let go when the root is dropped to make room`() {
        var tree = Tree()
        let root = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var memory = AttributionMemory(capacity: 1)
        _ = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)
        tree.exec(root, .otherAgent)
        _ = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)
        #expect(memory.chains.count == 2)

        let another = tree.add(710, at: 30, parent: Tree.launchd, .editorAgent)
        _ = Fixture.resolver.resolve(another, in: tree.snapshot, memory: &memory)

        #expect(memory.evictions == 1)
        #expect(Set(memory.chains.keys) == [Fixture.root(another, FixtureRecognizer.editorAgent)])
    }

    @Test func `a chain kept for its root is still held by the members in it after the root is forgotten`() {
        var tree = Tree()
        let root = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let member = tree.add(701, at: 21, parent: root, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)
        tree.exec(root, .otherAgent)
        _ = Fixture.resolver.resolve(root, in: tree.snapshot, memory: &memory)

        memory.forget(root)

        #expect(memory.chain(of: Fixture.root(root)) == SessionChain.none)
        #expect(memory.chain(of: Fixture.root(root, FixtureRecognizer.otherAgent)) == nil)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))
    }

    @Test func `however many agents processes run in turn, the memory holds at most twice its capacity in chains`() {
        // Three processes each run twenty agents in turn, in a memory of three: past three chains kept only for
        // their roots, the memory lets the chain of the session a root leaves go, and says it may have lost sessions.
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory(capacity: 3)
        let roots = (0 ..< 3).map { tree.add(Int32(700 + $0), at: Int64(20 + $0), parent: Tree.launchd, .curl) }
        var most = 0
        for number in 0 ..< 20 {
            for root in roots {
                tree.exec(root, NumberedAgents.program(number))
                _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
                most = max(most, memory.chains.count)
            }
        }

        #expect(memory.evictions == 0)
        #expect(most == 6)
        #expect(memory.mayHaveLostSessions)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))
    }

    @Test func `a chain held again no longer takes room kept for roots, so going back and forth lets none go`() {
        // A root runs two agents in turn in a memory of two. Each return holds the chain again, so one chain at a
        // time is kept only for the root (review mutation N15).
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory(capacity: 2)
        let root = tree.add(700, at: 20, parent: Tree.launchd, NumberedAgents.program(0))
        var answers: [Attribution] = []
        for turn in 0 ..< 6 {
            tree.exec(root, NumberedAgents.program(turn % 2))
            answers.append(resolver.resolve(root, in: tree.snapshot, memory: &memory))
        }

        #expect(!memory.mayHaveLostSessions)
        #expect(answers[4].enclosing == SessionChain.none)
        #expect(answers[5].enclosing == Fixture.inside(NumberedAgents.session(root, 0)))
    }

    @Test func `forgetting a root frees the room its kept chains took, so later roots lose none`() {
        // Roots in turn each leave a session, whose chain is then kept only for them, and are forgotten, in a memory
        // of two (review mutation N16).
        let resolver = LineageResolver(recognizer: NumberedAgents())
        var tree = Tree()
        var memory = AttributionMemory(capacity: 2)
        for index in 0 ..< 4 {
            let program = NumberedAgents.program(0)
            let root = tree.add(Int32(700 + index), at: Int64(20 + index), parent: Tree.launchd, program)
            _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
            tree.exec(root, NumberedAgents.program(1))
            _ = resolver.resolve(root, in: tree.snapshot, memory: &memory)
            #expect(memory.chain(of: NumberedAgents.session(root, 0)) == SessionChain.none)
            tree.remove(root)
            memory.forget(root)
        }

        #expect(!memory.mayHaveLostSessions)
        #expect(memory.chains.isEmpty)
    }

    @Test func `a chain is let go once the last process in its session is forgotten`() {
        var filled = FilledMemory(capacity: 8, children: 2)
        let session = Fixture.root(filled.agent)

        filled.memory.forget(filled.keys[0])
        filled.memory.forget(filled.keys[1])
        #expect(filled.memory.chain(of: session) == SessionChain.none)
        filled.memory.forget(filled.agent)

        #expect(filled.memory.chain(of: session) == nil)
        #expect(filled.memory.chains.isEmpty)
    }

    @Test func `emptying the memory lets every chain go, and a root decided afterwards never gets an old one`() {
        var tree = Tree()
        let outer = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let inner = tree.add(701, at: 21, parent: outer, .otherAgent)
        var memory = AttributionMemory()
        let first = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)
        #expect(first.enclosing == Fixture.inside(Fixture.root(outer)))

        // The outer agent exits and the inner root is handed to launchd. The registry changes, so the owner
        // empties the memory.
        tree.remove(outer)
        tree.reparent(inner, to: Tree.launchd)
        memory.removeAll()
        #expect(memory.chains.isEmpty)
        let again = Fixture.resolver.resolve(inner, in: tree.snapshot, memory: &memory)

        #expect(again.session == first.session)
        #expect(again.enclosing == SessionChain.notKnown)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))
    }

    @Test func `through moves, forgetting, drops and emptying, the chains held are only what the entries need`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let first = tree.add(701, at: 21, parent: agent, .curl)
        let second = tree.add(702, at: 22, parent: agent, .curl)
        var memory = AttributionMemory(capacity: 3)
        for key in [first, second] {
            _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))

        // Another session drops the first child, the process used least recently.
        let other = tree.add(710, at: 30, parent: Tree.launchd, .otherAgent)
        _ = Fixture.resolver.resolve(other, in: tree.snapshot, memory: &memory)
        #expect(memory.evictions == 1)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))

        // The agent runs another agent in its place, so it moves to a session of its own.
        tree.exec(agent, .editorAgent)
        _ = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)
        #expect(memory.session(of: agent)?.agent == FixtureRecognizer.editorAgent)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))

        // The second child, the last process left in the first session, exits and is forgotten. The first session's
        // chain stays for its root, the agent, which the memory still remembers (H2); forgetting it lets it go.
        memory.forget(second)
        #expect(memory.chain(of: Fixture.root(agent)) == SessionChain.none)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))
        memory.forget(agent)
        #expect(memory.chain(of: Fixture.root(agent)) == nil)
        #expect(Self.holdsOnlyWhatEntriesNeed(memory))

        memory.removeAll()
        #expect(memory.chains.isEmpty)
    }
}

@Suite("How large the memory must be")
struct MemoryCapacityTests {
    @Test func `a memory as large as the live processes, with exited ones forgotten, drops none of them`() {
        var filled = FilledMemory(capacity: 8, children: 7)
        // Three children exit and are forgotten; three new ones start.
        for key in filled.keys.prefix(3) {
            filled.tree.remove(key)
            filled.memory.forget(key)
        }
        for index in 0 ..< 3 {
            let key = filled.tree.add(Int32(900 + index), at: Int64(60 + index), parent: filled.agent, .curl)
            _ = filled.resolve(key)
        }

        #expect(filled.memory.evictions == 0)
        #expect(filled.memory.count == 8)
    }

    @Test func `starting more processes than the capacity can push a chosen one out, and the count says so`() {
        // A worker the agent left under launchd rests on the memory alone.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        let worker = tree.add(702, at: 22, parent: subshell, .worker)
        var memory = AttributionMemory(capacity: 4)
        _ = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)
        tree.remove(subshell)
        tree.reparent(worker, to: Tree.launchd)

        for index in 0 ..< 4 {
            let child = tree.add(Int32(800 + index), at: Int64(30 + index), parent: agent, .curl)
            _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)
        }
        let result = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)

        #expect(result.session == nil)
        #expect(memory.evictions > 0)
    }
}
