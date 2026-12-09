// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

struct AttributionMemoryTests {
    /// An agent with `children` children, each resolved in turn into a memory of `capacity`.
    static func filled(capacity: Int, children: Int) -> (Tree, ProcessKey, [ProcessKey], AttributionMemory) {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var memory = AttributionMemory(capacity: capacity)
        var keys: [ProcessKey] = []
        for index in 0 ..< children {
            let key = tree.add(Int32(800 + index), at: Int64(30 + index), parent: agent, .curl)
            keys.append(key)
            _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }
        return (tree, agent, keys, memory)
    }

    @Test func `a new memory is empty and holds the default number of processes`() {
        let memory = AttributionMemory()
        #expect(AttributionMemory.defaultCapacity == 2048)
        #expect(memory.capacity == AttributionMemory.defaultCapacity)
        #expect(memory.count == 0)
        #expect(memory.evictions == 0)
    }

    @Test func `it never holds more than its capacity, and counts what it had to drop`() {
        let (_, _, _, memory) = Self.filled(capacity: 4, children: 6)

        #expect(memory.count == 4)
        #expect(memory.evictions == 3)
    }

    @Test func `the process used least recently is the one dropped`() {
        let (tree, agent, keys, filled) = Self.filled(capacity: 3, children: 2)
        var memory = filled
        // Holds the agent and both children. Use the first child again, then add a third.
        _ = Fixture.resolver.resolve(keys[0], in: tree.snapshot, memory: &memory)
        var grown = tree
        let third = grown.add(900, at: 60, parent: Tree.launchd, .agent)
        _ = Fixture.resolver.resolve(third, in: grown.snapshot, memory: &memory)

        #expect(memory.session(of: keys[1]) == nil)
        #expect(memory.session(of: keys[0]) != nil)
        #expect(memory.session(of: agent) != nil)
        #expect(memory.evictions == 1)
    }

    @Test func `a dropped process that has lost its parent says its lineage is incomplete`() {
        let (filledTree, agent, keys, filled) = Self.filled(capacity: 2, children: 2)
        var tree = filledTree
        var memory = filled
        #expect(memory.session(of: keys[0]) == nil)

        // The agent exits: gone from the table, and forgotten as the scanner does on an exit.
        tree.remove(agent)
        memory.forget(agent)
        let result = Fixture.resolver.resolve(keys[0], in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.program(.curl))
        #expect(result.walkEnd == .parentGone)
        #expect(result.strength == .incomplete)
    }

    @Test func `forgetting a process that exited frees its place without counting an eviction`() {
        let (_, _, keys, filled) = Self.filled(capacity: 8, children: 3)
        var memory = filled
        let before = memory.count

        memory.forget(keys[1])

        #expect(memory.count == before - 1)
        #expect(memory.session(of: keys[1]) == nil)
        #expect(memory.evictions == 0)
    }

    @Test func `removing everything leaves an empty memory of the same capacity`() {
        let (_, _, _, filled) = Self.filled(capacity: 8, children: 3)
        var memory = filled

        memory.removeAll()

        #expect(memory.count == 0)
        #expect(memory.capacity == 8)
        #expect(memory.entries.isEmpty)
    }

    @Test func `a capacity below one is raised to one`() {
        #expect(AttributionMemory(capacity: 0).capacity == 1)
        #expect(AttributionMemory(capacity: -5).capacity == 1)
    }
}
