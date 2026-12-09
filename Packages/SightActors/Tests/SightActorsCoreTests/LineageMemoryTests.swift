// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

@Suite("Same input, same answer")
struct SameInputSameAnswerTests {
    /// Every case in one table: agents, apps, macOS, a helper with a responsible process, a cut chain and a loop.
    static func everything() -> Tree {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        tree.add(702, at: 22, parent: subshell, .git)
        tree.add(703, at: 23, parent: agent, .agent)
        let other = tree.add(704, at: 24, parent: subshell, .otherAgent)
        tree.add(705, at: 25, parent: other, .curl)
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        tree.add(451, at: 9, parent: editor, .editorAgent)
        tree.add(452, at: 10, parent: editor, .git)
        tree.add(300, at: 1, parent: Tree.launchd, .systemDaemon)
        tree.add(310, at: 40, parent: Tree.key(309, at: 39), .curl)
        tree.add(810, at: 40, parent: Tree.key(811, at: 40), .posixShell)
        tree.add(811, at: 40, parent: Tree.key(810, at: 40), .posixShell)
        tree.add(320, at: 41, parent: Tree.launchd, .unreadable)
        let assistant = tree.add(470, at: 2, parent: Tree.launchd, .assistant)
        let fetcher = tree.add(471, at: 3, parent: Tree.launchd, .assistantFetcher, responsible: assistant)
        tree.add(472, at: 4, parent: fetcher, .curl)
        return tree
    }

    @Test func `resolving in any order gives the same answers and the same memory`() {
        let tree = Self.everything()
        let keys = tree.processes.map(\.key)
        var forwardMemory = AttributionMemory()
        var backwardMemory = AttributionMemory()

        let forward = keys.map { Fixture.resolver.resolve($0, in: tree.snapshot, memory: &forwardMemory) }
        let backward = keys.reversed().map {
            Fixture.resolver.resolve($0, in: tree.snapshot, memory: &backwardMemory)
        }

        #expect(forward == Array(backward.reversed()))
        #expect(forwardMemory.entries == backwardMemory.entries)
    }

    @Test func `resolving again with the same table gives the same answer`() {
        let tree = Self.everything()
        var memory = AttributionMemory()
        for key in tree.processes.map(\.key) {
            let first = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
            let second = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
            #expect(first == second)
        }
    }

    @Test func `only sessions are remembered`() {
        let tree = Self.everything()
        var memory = AttributionMemory()
        for key in tree.processes.map(\.key) {
            _ = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }

        // The agent, its four descendants, the editor's agent and the assistant are in sessions. The terminal
        // shell, the editor, its git, the daemon, the cut curl, the loop and the unreadable process are not.
        // Nor is the fetcher's session remembered, since it came through its responsible process, so the
        // fetcher's own child is in no session.
        #expect(memory.count == 8)
    }
}

/// A recognizer that knows no agent: the registry after a refresh that dropped them all.
struct NoAgentRecognizer: SessionRootRecognizer {
    func sessionRoot(_: ObservedProcess) -> AgentMatch? {
        nil
    }
}

/// A recognizer that knows the example agent under another key: the registry after a refresh that renamed it.
struct RenamingRecognizer: SessionRootRecognizer {
    static let renamed = AgentKey(rawValue: "example-agent-renamed")

    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        FixtureRecognizer().sessionRoot(process).map { match in
            match.agent == FixtureRecognizer.exampleAgent ? AgentMatch(agent: Self.renamed, rule: match.rule) : match
        }
    }
}

@Suite("When the memory and the table disagree")
struct MemoryAgainstTableTests {
    @Test func `a remembered member whose parent is gone keeps its session when it runs a tool in its place`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.remove(agent)
        memory.forget(agent)
        tree.exec(child, .curl)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
        #expect(result.walkEnd == .parentGone)
    }

    @Test func `a remembered member that runs another agent in its place starts that agent's session, parent or not`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.remove(agent)
        memory.forget(agent)
        tree.exec(child, .otherAgent)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(child, FixtureRecognizer.otherAgent))
        #expect(result.link == .itself)
        #expect(memory.session(of: child)?.agent == FixtureRecognizer.otherAgent)
    }

    @Test func `a remembered member that runs its own agent's program again stays a member`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.remove(agent)
        tree.exec(child, .agent)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
    }

    @Test func `sessions remembered under an earlier registry stay until the memory is emptied`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)
        let refreshed = LineageResolver(recognizer: NoAgentRecognizer())

        let child = tree.add(701, at: 21, parent: agent, .curl)
        let root = refreshed.resolve(agent, in: tree.snapshot, memory: &memory)
        let member = refreshed.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(root.actor == Fixture.session(agent))
        #expect(root.link == .remembered)
        #expect(member.actor == Fixture.session(agent))
        #expect(member.strength == .remembered)

        memory.removeAll()
        let afterwards = refreshed.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(afterwards.session == nil)
        #expect(afterwards.actor == Fixture.app("/Applications/Example Terminal.app"))
    }

    @Test func `a registry that now names the agent otherwise starts a session under the new name`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)
        let refreshed = LineageResolver(recognizer: RenamingRecognizer())

        let root = refreshed.resolve(agent, in: tree.snapshot, memory: &memory)
        let member = refreshed.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(root.actor == Fixture.session(agent, RenamingRecognizer.renamed))
        // The member still holds the session it was found in until the memory is emptied.
        #expect(member.actor == Fixture.session(agent))
        #expect(member.link == .remembered)
    }
}

@Suite("The budget of links")
struct LinkBudgetTests {
    @Test func `a walk cut short gives the same answer whatever was remembered, and remembers nothing`() throws {
        let fixture = AgentChain(length: 33)
        let tree = fixture.tree
        let leaf = try #require(fixture.chain.last)
        let nearer = fixture.chain[fixture.chain.count - 2]
        var leafFirst = AttributionMemory()
        var nearerFirst = AttributionMemory()

        let cutFirst = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &leafFirst)
        _ = Fixture.resolver.resolve(nearer, in: tree.snapshot, memory: &leafFirst)
        _ = Fixture.resolver.resolve(nearer, in: tree.snapshot, memory: &nearerFirst)
        let cutSecond = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &nearerFirst)

        #expect(cutFirst == cutSecond)
        #expect(cutSecond.walkEnd == .depthLimit)
        #expect(cutSecond.session == nil)
        #expect(nearerFirst.session(of: nearer) == SessionRoot(
            process: fixture.agent,
            agent: FixtureRecognizer.exampleAgent,
            rule: .codeSignature
        ))
        #expect(nearerFirst.session(of: leaf) == nil)
        #expect(leafFirst.entries == nearerFirst.entries)
    }

    /// A helper below a chain of `links` shells under launchd, held responsible to an agent app launchd started.
    struct DeepHelper {
        var tree = Tree()
        var assistant: ProcessKey
        var helper: ProcessKey

        init(linksUp links: Int) {
            assistant = tree.add(470, at: 8, parent: Tree.launchd, .assistant)
            var parent = Tree.launchd
            for step in 0 ..< links {
                parent = tree.add(Int32(1000 + step), at: Int64(10 + step), parent: parent, .posixShell)
            }
            helper = tree.add(900, at: 100, parent: parent, .worker, responsible: assistant)
        }
    }

    @Test func `the hop to a responsible process is a link of the same budget`() {
        let within = DeepHelper(linksUp: 31)
        let beyond = DeepHelper(linksUp: 32)

        let found = Fixture.resolve(within.helper, in: within.tree)
        let notFollowed = Fixture.resolve(beyond.helper, in: beyond.tree)

        #expect(found.actor == Fixture.session(within.assistant, FixtureRecognizer.assistant))
        #expect(found.link == .responsibleProcess(within.assistant))
        #expect(notFollowed.session == nil)
        #expect(notFollowed.actor == Fixture.program(.worker))
        #expect(notFollowed.walkEnd == .launchd)
    }
}
