// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// An agent under launchd with a chain of shells under it, each the child of the one before.
struct AgentChain {
    var tree = Tree()
    var agent: ProcessKey
    /// The shells, nearest the agent first.
    var chain: [ProcessKey] = []

    init(length: Int) {
        agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        var parent = agent
        for step in 0 ..< length {
            parent = tree.add(Int32(1000 + step), at: Int64(30 + step), parent: parent, .posixShell)
            chain.append(parent)
        }
    }
}

@Suite("The walk and its bounds")
struct WalkBoundsTests {
    @Test func `an agent 32 links up is found`() throws {
        let fixture = AgentChain(length: 32)
        let leaf = try #require(fixture.chain.last)

        let result = Fixture.resolve(leaf, in: fixture.tree)

        #expect(LineageResolver<FixtureRecognizer>.depthLimit == 32)
        #expect(result.actor == Fixture.session(fixture.agent))
        #expect(result.link == .ancestor(depth: 32))
    }

    @Test func `an agent 33 links up is past the limit, and the answer says the walk was cut short`() throws {
        let fixture = AgentChain(length: 33)
        let leaf = try #require(fixture.chain.last)

        let result = Fixture.resolve(leaf, in: fixture.tree)

        #expect(result.actor != Fixture.session(fixture.agent))
        #expect(result.actor == Fixture.program(.posixShell))
        #expect(result.walkEnd == .depthLimit)
        #expect(result.strength == .incomplete)
    }

    @Test func `records that name each other as parents end the walk instead of looping`() {
        var tree = Tree()
        let first = Tree.key(810, at: 40)
        let second = Tree.key(811, at: 40)
        tree.add(810, at: 40, parent: second, .agent)
        tree.add(811, at: 40, parent: first, .posixShell)

        let result = Fixture.resolve(second, in: tree)

        #expect(result.walkEnd == .parentNotOlder)
        #expect(result.actor == Fixture.program(.posixShell))
    }

    @Test func `a record that names itself as its parent ends the walk`() {
        var tree = Tree()
        let key = Tree.key(820, at: 40)
        tree.add(820, at: 40, parent: key, .posixShell)

        #expect(Fixture.resolve(key, in: tree).walkEnd == .parentNotOlder)
    }

    @Test func `a parent the provider did not report ends the walk with its reason`() {
        var tree = Tree()
        let orphan = tree.add(830, at: 40, parent: .unknown(.notReported), .worker)

        let result = Fixture.resolve(orphan, in: tree)

        #expect(result.walkEnd == .parentUnknown(.notReported))
        #expect(result.strength == .incomplete)
    }

    @Test func `a parent pid below zero is not launchd, and a platform tool under it is not called macOS`() {
        var tree = Tree()
        let curl = tree.add(840, at: 40, parent: ProcessKey(pid: -1, startMicroseconds: 0), .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.walkEnd == .parentUnknown(.notReported))
        #expect(result.actor == Fixture.program(.curl))
        #expect(result.strength == .incomplete)
    }

    @Test func `pid 0 above any process but launchd is not launchd`() {
        var tree = Tree()
        let curl = tree.add(840, at: 40, parent: ProcessKey(pid: 0, startMicroseconds: 0), .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.walkEnd == .parentUnknown(.notReported))
        #expect(result.actor == Fixture.program(.curl))
        #expect(result.strength == .incomplete)
    }

    @Test func `pid 0 above launchd ends the walk as launchd does`() {
        var tree = Tree()
        let first = tree.add(1, at: 0, parent: ProcessKey(pid: 0, startMicroseconds: 0), .systemDaemon)

        let result = Fixture.resolve(first, in: tree)

        #expect(result.walkEnd == .launchd)
        #expect(result.actor == .system)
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

@Suite("Replacing the program")
struct ReplacingTheProgramTests {
    @Test func `a member that runs a tool in its place stays in the session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(701, at: 21, parent: agent, .posixShell)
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
        let child = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        tree.exec(child, .otherAgent)
        let result = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(child, FixtureRecognizer.otherAgent))
        #expect(result.enclosing == Fixture.inside(Fixture.root(agent)))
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
        let subshell = tree.add(600, at: 30, parent: shell, .posixShell)
        var memory = AttributionMemory()
        #expect(Fixture.resolver.resolve(subshell, in: tree.snapshot, memory: &memory).actor != Fixture
            .session(subshell))

        tree.exec(subshell, .agent)
        let result = Fixture.resolver.resolve(subshell, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(subshell))
        #expect(result.link == .itself)
    }

    @Test func `a member stays in its session when an ancestor starts another agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let middle = tree.add(701, at: 21, parent: agent, .posixShell)
        let leaf = tree.add(702, at: 22, parent: middle, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &memory)

        tree.exec(middle, .otherAgent)
        let result = Fixture.resolver.resolve(leaf, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
    }

    @Test func `a member that left for another agent's session and runs its first agent again is inside both`() {
        // Left over from M2-04: membership follows the latest answer, and the memory moves with it. A process that
        // remembers a session of its own never joins another by `exec` (review H1): it does not rejoin its first
        // session, it starts one of that agent inside the sessions it was in.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let member = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        let before = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        tree.exec(member, .otherAgent)
        let away = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)
        // A child it starts while away is in the session it is in then.
        let child = tree.add(702, at: 22, parent: member, .curl)
        _ = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)
        tree.exec(member, .agent)
        let back = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)
        let childAfter = Fixture.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        let session = Fixture.root(agent)
        let other = Fixture.root(member, FixtureRecognizer.otherAgent)
        #expect(before.session == session)
        #expect(away.session == other)
        #expect(away.enclosing == Fixture.inside(session))
        #expect(back.session == Fixture.root(member))
        #expect(back.link == .itself)
        #expect(back.enclosing == Fixture.inside(session, other))
        #expect(memory.session(of: member) == Fixture.root(member))
        // What it started while away stays where it was started, and that session keeps its chain.
        #expect(childAfter.session == other)
        #expect(childAfter.link == .remembered)
        #expect(childAfter.enclosing == Fixture.inside(session))
        #expect(memory.chain(of: other) == Fixture.inside(session))
    }

    @Test func `a member that runs its first agent again moves to the new session, and the memory moves with it`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let member = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        tree.exec(member, .otherAgent)
        _ = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)
        tree.exec(member, .agent)
        let back = Fixture.resolver.resolve(member, in: tree.snapshot, memory: &memory)

        let other = Fixture.root(member, FixtureRecognizer.otherAgent)
        #expect(back.session == Fixture.root(member))
        #expect(memory.entries == [agent: Fixture.root(agent), member: Fixture.root(member)])
        #expect(memory.chain(of: Fixture.root(agent)) == SessionChain.none)
        #expect(memory.chain(of: Fixture.root(member)) == Fixture.inside(Fixture.root(agent), other))
    }
}

@Suite("Agents inside agents")
struct AgentsInsideAgentsTests {
    @Test func `an agent run inside its own agent's session joins that session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: outer, .zsh)
        let inner = tree.add(702, at: 22, parent: subshell, .agent)
        let curl = tree.add(703, at: 23, parent: inner, .curl)

        #expect(Fixture.resolve(inner, in: tree).actor == Fixture.session(outer))
        #expect(Fixture.resolve(inner, in: tree).link == .ancestor(depth: 2))
        #expect(Fixture.resolve(curl, in: tree).actor == Fixture.session(outer))
    }

    @Test func `a different agent run inside a session starts its own`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: outer, .zsh)
        let inner = tree.add(702, at: 22, parent: subshell, .otherAgent)
        let curl = tree.add(703, at: 23, parent: inner, .curl)

        let innerSession = Fixture.session(inner, FixtureRecognizer.otherAgent)
        #expect(Fixture.resolve(inner, in: tree).actor == innerSession)
        #expect(Fixture.resolve(curl, in: tree).actor == innerSession)
        #expect(Fixture.resolve(curl, in: tree).enclosing == Fixture.inside(Fixture.root(outer)))
        #expect(Fixture.resolve(curl, in: tree).link == .ancestor(depth: 1))
    }
}

@Suite("Helpers started by launchd or XPC")
struct HelpersStartedByLaunchdOrXPCTests {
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

    @Test func `a system helper with no responsible process reported is macOS, but may have been detached`() {
        var tree = Tree()
        let helper = tree.add(490, at: 9, parent: Tree.launchd, .webNetworking)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == .system)
        #expect(result.strength == .incomplete)
        #expect(result.whyIncomplete == .mayHaveBeenDetached(.notReported(.notCovered)))
    }

    @Test func `a system helper reported responsible for itself is macOS, observed`() {
        var tree = Tree()
        let helper = tree.add(490, at: 9, parent: Tree.launchd, .webNetworking, responsible: Tree.key(490, at: 9))

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == .system)
        #expect(result.responsibility == .itself)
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
