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
