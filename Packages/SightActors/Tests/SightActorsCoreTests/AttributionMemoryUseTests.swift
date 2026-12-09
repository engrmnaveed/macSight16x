// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

// The resolver always reads a process's entry before it writes it, so whether a write alone counts as a use
// cannot be seen through the resolver. These tests use the memory's internal reading and writing directly.

@Suite("What counts as a use of the memory")
struct MemoryUseTests {
    static func root(_ pid: Int32) -> SessionRoot {
        SessionRoot(process: Tree.key(pid, at: 20), agent: FixtureRecognizer.exampleAgent, rule: .codeSignature)
    }

    @Test func `reading a process's entry counts as a use`() {
        var memory = AttributionMemory(capacity: 2)
        memory.remember(Self.root(1), chain: .none, for: Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(11, at: 31))

        _ = memory.recall(Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(12, at: 32))

        #expect(memory.session(of: Tree.key(10, at: 30)) != nil)
        #expect(memory.session(of: Tree.key(11, at: 31)) == nil)
    }

    @Test func `writing a process's entry again counts as a use`() {
        var memory = AttributionMemory(capacity: 2)
        memory.remember(Self.root(1), chain: .none, for: Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(11, at: 31))

        memory.remember(Self.root(2), chain: .none, for: Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(12, at: 32))

        #expect(memory.session(of: Tree.key(10, at: 30)) == Self.root(2))
        #expect(memory.session(of: Tree.key(11, at: 31)) == nil)
    }

    @Test func `looking at an entry from outside is not a use`() {
        var memory = AttributionMemory(capacity: 2)
        memory.remember(Self.root(1), chain: .none, for: Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(11, at: 31))

        _ = memory.session(of: Tree.key(10, at: 30))
        memory.remember(Self.root(1), chain: .none, for: Tree.key(12, at: 32))

        #expect(memory.session(of: Tree.key(10, at: 30)) == nil)
    }
}
