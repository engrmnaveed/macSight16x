// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// A change of registry file keeps the memory (actors-and-agents §2, Memory): a process remembered in a session keeps
// it, every chain held at the change says it may be incomplete, and from then on the memory may have lost sessions.

@Suite("The memory across a change of registry file")
struct AttributionMemoryRegistryChangeTests {
    /// An agent started from a terminal, a tool it ran, and the agent's own agent child, each resolved.
    struct Resolved {
        var tree = Tree()
        var memory = AttributionMemory()
        let agent: ProcessKey
        let tool: ProcessKey
        let inner: ProcessKey

        init() {
            let shell = Fixture.terminalShell(in: &tree)
            agent = tree.add(700, at: 20, parent: shell, .agent)
            tool = tree.add(701, at: 21, parent: agent, .curl)
            inner = tree.add(702, at: 22, parent: agent, .otherAgent)
            for key in [tool, inner] {
                _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
            }
        }
    }

    @Test func `a change of file forgets nothing and marks every chain it holds possibly incomplete`() {
        var resolved = Resolved()
        let entries = resolved.memory.entries
        resolved.memory.markEnded(Fixture.root(resolved.agent))
        #expect(resolved.memory.chains.values.allSatisfy { $0.isComplete })
        #expect(!resolved.memory.mayHaveLostSessions)

        resolved.memory.noteRegistryChange()

        #expect(resolved.memory.entries == entries)
        #expect(resolved.memory.registryChanges == 1)
        #expect(!resolved.memory.wasEmptied)
        #expect(resolved.memory.mayHaveLostSessions)
        #expect(!resolved.memory.chains.isEmpty)
        #expect(resolved.memory.chains.values.allSatisfy { !$0.isComplete })
        #expect(resolved.memory.hasEnded(Fixture.root(resolved.agent)))
    }

    @Test func `after a change, a remembered process keeps its session; a chain built afresh may be incomplete`() {
        var resolved = Resolved()
        resolved.memory.noteRegistryChange()

        let tool = Fixture.resolver.resolve(resolved.tool, in: resolved.tree.snapshot, memory: &resolved.memory)
        #expect(tool.actor == Fixture.session(resolved.agent))
        #expect(tool.enclosing?.isComplete == false)

        // A new agent started afterwards from the terminal has a chain of its own, built after the change.
        let shell = Tree.key(502, at: 12)
        let later = resolved.tree.add(800, at: 40, parent: shell, .agent)
        let answer = Fixture.resolver.resolve(later, in: resolved.tree.snapshot, memory: &resolved.memory)
        #expect(answer.actor == Fixture.session(later))
        #expect(answer.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }
}
