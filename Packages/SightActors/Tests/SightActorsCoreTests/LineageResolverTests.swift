// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct `The walk and its bounds` {
    /// An agent with a chain of shells under it, each the child of the one before. Returns the agent and the
    /// chain, nearest the agent first.
    static func chain(of length: Int) -> (tree: Tree, agent: ProcessKey, chain: [ProcessKey]) {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var chain: [ProcessKey] = []
        var parent = agent
        for step in 0 ..< length {
            parent = tree.add(Int32(1000 + step), at: Int64(30 + step), parent: parent, .sh)
            chain.append(parent)
        }
        return (tree, agent, chain)
    }

    @Test func `an agent 32 links up is found`() throws {
        let (tree, agent, chain) = Self.chain(of: 32)
        let leaf = try #require(chain.last)

        let result = Fixture.resolve(leaf, in: tree)

        #expect(LineageResolver<FixtureRecognizer>.depthLimit == 32)
        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 32))
    }

    @Test func `an agent 33 links up is past the limit, and the answer says the walk was cut short`() throws {
        let (tree, agent, chain) = Self.chain(of: 33)
        let leaf = try #require(chain.last)

        let result = Fixture.resolve(leaf, in: tree)

        #expect(result.actor != Fixture.session(agent))
        #expect(result.actor == Fixture.program(.sh))
        #expect(result.walkEnd == .depthLimit)
        #expect(result.strength == .incomplete)
    }

    @Test func `records that name each other as parents end the walk instead of looping`() {
        var tree = Tree()
        let first = Tree.key(810, at: 40)
        let second = Tree.key(811, at: 40)
        tree.add(810, at: 40, parent: second, .agent)
        tree.add(811, at: 40, parent: first, .sh)

        let result = Fixture.resolve(second, in: tree)

        #expect(result.walkEnd == .parentNotOlder)
        #expect(result.actor == Fixture.program(.sh))
    }

    @Test func `a record that names itself as its parent ends the walk`() {
        var tree = Tree()
        let key = Tree.key(820, at: 40)
        tree.add(820, at: 40, parent: key, .sh)

        #expect(Fixture.resolve(key, in: tree).walkEnd == .parentNotOlder)
    }

    @Test func `a parent the provider did not report ends the walk with its reason`() {
        var tree = Tree()
        let orphan = tree.add(830, at: 40, parent: .unknown(.notReported), .worker)

        let result = Fixture.resolve(orphan, in: tree)

        #expect(result.walkEnd == .parentUnknown(.notReported))
        #expect(result.strength == .incomplete)
    }

    @Test func `launchd is known by its pid, whatever a record calls itself`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        // A process at launchd's path that is not pid 1 is just another parent.
        let impostor = tree.add(840, at: 21, parent: agent, .team("/sbin/launchd", id: "com.example.launchd"))
        let child = tree.add(841, at: 22, parent: impostor, .curl)

        let result = Fixture.resolve(child, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 2))
    }
}

struct `Replacing the program` {
    @Test func `a member that runs a tool in its place stays in the session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .sh)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.exec(child, .curl)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 1))
    }

    @Test func `a member that replaces itself with another agent starts that agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .sh)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.exec(child, .otherAgent)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(child, FixtureRecognizer.otherAgent))
        #expect(result.link == .itself)
        #expect(memory.session(of: child) == SessionRoot(
            process: child,
            agent: FixtureRecognizer.otherAgent,
            rule: .codeSignature
        ))
    }

    @Test func `a child seen before it replaced the agent's program is a member, not a second root`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        // Forked, not yet replaced: it still carries the agent's program and signature.
        let copy = tree.add(701, at: 21, parent: agent, .agent)

        let result = Fixture.resolve(copy, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 1))
    }

    @Test func `a session root that replaces its program stays the root of its session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .node)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.exec(agent, .node)
        let root = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)
        let member = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(root.actor == Fixture.session(agent))
        #expect(root.link == .remembered)
        #expect(member.actor == Fixture.session(agent))
    }

    @Test func `a shell outside any session that replaces itself with an agent becomes a root`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let sh = tree.add(600, at: 30, parent: shell, .sh)
        var memory = AttributionMemory()
        #expect(Fixture.resolver.resolve(sh, in: tree.snapshot, memory: &memory).actor != Fixture.session(sh))

        tree.exec(sh, .agent)
        let result = Fixture.resolver.resolve(sh, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(sh))
        #expect(result.link == .itself)
    }

    @Test func `a member stays in its session when an ancestor starts another agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let middle = tree.add(701, at: 21, parent: agent, .sh)
        let leaf = tree.add(702, at: 22, parent: middle, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &memory)

        tree.exec(middle, .otherAgent)
        let result = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
    }
}

struct `Agents inside agents` {
    @Test func `an agent run inside its own agent's session joins that session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let sh = tree.add(701, at: 21, parent: outer, .zsh)
        let inner = tree.add(702, at: 22, parent: sh, .agent)
        let curl = tree.add(703, at: 23, parent: inner, .curl)

        #expect(Fixture.resolve(inner, in: tree).actor == Fixture.session(outer))
        #expect(Fixture.resolve(inner, in: tree).link == .ancestor(depth: 2))
        #expect(Fixture.resolve(curl, in: tree).actor == Fixture.session(outer))
    }

    @Test func `a different agent run inside a session starts its own`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let sh = tree.add(701, at: 21, parent: outer, .zsh)
        let inner = tree.add(702, at: 22, parent: sh, .otherAgent)
        let curl = tree.add(703, at: 23, parent: inner, .curl)

        #expect(Fixture.resolve(inner, in: tree).actor == Fixture.session(inner, FixtureRecognizer.otherAgent))
        #expect(Fixture.resolve(curl, in: tree).actor == Fixture.session(inner, FixtureRecognizer.otherAgent))
        #expect(Fixture.resolve(curl, in: tree).link == .ancestor(depth: 1))
    }
}

struct `Helpers started by launchd or XPC` {
    static let assistantBundle = "/Applications/Example Assistant.app"

    @Test func `with no responsible process, an agent app's helper is its bundle and joins no session`() {
        var tree = Tree()
        tree.add(470, at: 8, parent: Tree.launchd, .assistant)
        let fetcher = tree.add(471, at: 9, parent: Tree.launchd, .assistantFetcher)

        let result = Fixture.resolve(fetcher, in: tree)

        #expect(result.actor == Fixture.app(Self.assistantBundle))
        #expect(result.link == .itself)
        #expect(result.walkEnd == .launchd)
    }

    @Test func `a responsible process the provider reports leads the helper into the agent's session`() {
        var tree = Tree()
        let assistant = tree.add(470, at: 8, parent: Tree.launchd, .assistant)
        let fetcher = tree.add(471, at: 9, parent: Tree.launchd, .assistantFetcher, responsible: assistant)

        let result = Fixture.resolve(fetcher, in: tree)

        #expect(result.actor == Fixture.session(assistant, FixtureRecognizer.assistant))
        #expect(result.link == .responsibleProcess(assistant))
        #expect(result.strength == .observed)
    }

    @Test func `a system helper with no responsible process is macOS`() {
        var tree = Tree()
        let helper = tree.add(490, at: 9, parent: Tree.launchd, .webNetworking)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == .system)
        #expect(result.strength == .observed)
    }

    @Test func `a system helper working for an app the provider names is that app`() {
        var tree = Tree()
        let browser = tree.add(480, at: 8, parent: Tree.launchd, .browser)
        let helper = tree.add(490, at: 9, parent: Tree.launchd, .webNetworking, responsible: browser)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Browser.app"))
        #expect(result.link == .responsibleProcess(browser))
    }

    @Test func `a process the provider holds responsible for itself is resolved as itself`() {
        var tree = Tree()
        let key = Tree.key(480, at: 8)
        tree.add(480, at: 8, parent: Tree.launchd, .browser, responsible: key)

        let result = Fixture.resolve(key, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Browser.app"))
        #expect(result.link == .itself)
    }
}

struct `Fallbacks and not knowing` {
    @Test func `a daemon of macOS that launchd started is macOS`() {
        var tree = Tree()
        let daemon = tree.add(300, at: 1, parent: Tree.launchd, .systemDaemon)

        let result = Fixture.resolve(daemon, in: tree)

        #expect(result.actor == .system)
        #expect(result.link == .itself)
        #expect(result.walkEnd == .launchd)
    }

    @Test func `a platform tool whose lineage was cut short is named by its program, not as macOS`() {
        var tree = Tree()
        let curl = tree.add(300, at: 40, parent: Tree.key(299, at: 39), .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == Fixture.program(.curl))
        #expect(result.strength == .incomplete)
    }

    @Test func `a program inside an app's bundle is that app before anything its parents say`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let cli = tree.add(600, at: 40, parent: shell, .containersCLI)

        let result = Fixture.resolve(cli, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Containers.app"))
        #expect(result.link == .itself)
    }

    @Test func `a process the provider could read nothing about is not known`() {
        var tree = Tree()
        let blank = tree.add(310, at: 40, parent: Tree.launchd, .unreadable)

        let result = Fixture.resolve(blank, in: tree)

        #expect(result.actor == .notKnown(.notReported))
        #expect(result.strength == .none)
    }
}

struct `Recognizing an agent` {
    @Test func `a program with an agent's name and path but another signature starts no session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let lookAlike = tree.add(700, at: 20, parent: shell, .agentLookAlike)
        let child = tree.add(701, at: 21, parent: lookAlike, .curl)

        #expect(Fixture.resolve(lookAlike, in: tree).actor == Fixture.app("/Applications/Example Terminal.app"))
        #expect(Fixture.resolve(child, in: tree).actor == Fixture.app("/Applications/Example Terminal.app"))
    }

    @Test func `a match that claims a signature the process does not have is refused`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let lookAlike = tree.add(700, at: 20, parent: shell, .agentLookAlike)
        let resolver = LineageResolver(recognizer: CarelessRecognizer())
        var memory = AttributionMemory()

        let result = resolver.resolve(lookAlike, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.app("/Applications/Example Terminal.app"))
        #expect(memory.count == 0)
    }

    @Test func `a match on the signature it claims is accepted from the same recognizer`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let resolver = LineageResolver(recognizer: CarelessRecognizer())
        var memory = AttributionMemory()

        let result = resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
    }

    @Test func `match rules are the registry's two kinds, strongest first, and none of them is a name alone`() {
        // actors-and-agents §3: team and signing identifier together, then a name with a path constraint.
        // The registry (M2-05) adds kinds; the resolver does not lead it.
        #expect(MatchRule.allCases == [.codeSignature, .executablePath])
        #expect(MatchRule.codeSignature > MatchRule.executablePath)
    }
}

struct `Same input, same answer` {
    /// Every case in one table: agents, apps, macOS, a cut chain and a loop.
    static func everything() -> Tree {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let sh = tree.add(701, at: 21, parent: agent, .sh)
        tree.add(702, at: 22, parent: sh, .git)
        tree.add(703, at: 23, parent: agent, .agent)
        let other = tree.add(704, at: 24, parent: sh, .otherAgent)
        tree.add(705, at: 25, parent: other, .curl)
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        tree.add(451, at: 9, parent: editor, .editorAgent)
        tree.add(452, at: 10, parent: editor, .git)
        tree.add(300, at: 1, parent: Tree.launchd, .systemDaemon)
        tree.add(310, at: 40, parent: Tree.key(309, at: 39), .curl)
        tree.add(810, at: 40, parent: Tree.key(811, at: 40), .sh)
        tree.add(811, at: 40, parent: Tree.key(810, at: 40), .sh)
        tree.add(320, at: 41, parent: Tree.launchd, .unreadable)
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

        // The terminal shell, the editor, its git, the daemon, the cut curl, the loop and the unreadable
        // process have no session; the agent, its four descendants and the editor's agent do.
        #expect(memory.count == 7)
    }
}
