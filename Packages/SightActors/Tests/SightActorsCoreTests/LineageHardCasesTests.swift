// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// The rows of the table "What makes lineage hard" in docs/engineering/actors-and-agents.md §2 that are about
// the process tree. The rows about apps and sandboxes are in LineageHardCasesAppsTests.swift.

@Suite("Short-lived children")
struct ShortLivedChildrenTests {
    @Test func `a child that is alive when resolved is in the agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(800, at: 30, parent: agent, .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 1))
        #expect(result.strength == .observed)
    }

    @Test func `a child that has exited keeps the session it was given while it was alive`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(800, at: 30, parent: agent, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(curl, in: tree.snapshot, memory: &memory)

        tree.remove(curl)
        let result = Fixture.resolver.resolve(curl, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
        #expect(result.walkEnd == .notInTable)
        #expect(result.strength == .remembered)
    }

    @Test func `a child never seen alive is not known, and another process on its pid lends it nothing`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        // A later process on the same pid, in the agent's session.
        tree.add(800, at: 90, parent: agent, .git)
        let missed = Tree.key(800, at: 30)

        let result = Fixture.resolve(missed, in: tree)

        #expect(result.actor == .notKnown(.notReported))
        #expect(result.walkEnd == .notInTable)
        #expect(result.strength == .none)
    }

    @Test func `grandchildren listed together with their parents are in the session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        let git = tree.add(702, at: 22, parent: subshell, .git)
        let remote = tree.add(703, at: 23, parent: git, .gitRemote)

        let result = Fixture.resolve(remote, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 3))
        #expect(result.strength == .observed)
    }
}

@Suite("Re-parenting")
struct ReParentingTests {
    @Test func `a worker resolved before its shell exited stays in the session under launchd`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        let worker = tree.add(702, at: 22, parent: subshell, .worker)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)

        // The shell exits; a provider that reads the parent now sees launchd.
        tree.remove(subshell)
        tree.reparent(worker, to: Tree.launchd)
        let result = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
        #expect(result.walkEnd == .launchd)
        #expect(result.strength == .remembered)
    }

    @Test func `a worker first resolved after its shell exited takes the shell's remembered session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(subshell, in: tree.snapshot, memory: &memory)

        // The scanner recorded the worker's parent at first sight; the shell is gone by the time it is resolved.
        let worker = tree.add(702, at: 22, parent: subshell, .worker)
        tree.remove(subshell)
        let result = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
        #expect(result.walkEnd == .remembered)
        #expect(result.strength == .remembered)
    }

    @Test func `a process first seen after it was handed to launchd is not given to the agent`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(700, at: 20, parent: shell, .agent)
        let worker = tree.add(702, at: 22, parent: Tree.launchd, .worker)

        let result = Fixture.resolve(worker, in: tree)

        #expect(result.actor == Fixture.program(.worker))
        #expect(result.link == .itself)
        #expect(result.walkEnd == .launchd)
    }

    @Test func `a double-forked daemon whose middle process was never seen says its lineage is incomplete`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let middle = Tree.key(701, at: 21)
        let daemon = tree.add(702, at: 22, parent: middle, .worker)

        let result = Fixture.resolve(daemon, in: tree)

        #expect(result.actor == Fixture.program(.worker))
        #expect(result.walkEnd == .parentGone)
        #expect(result.strength == .incomplete)
        #expect(result.actor != Fixture.session(agent))
    }

    @Test func `a child that detaches into its own session keeps its parent and the agent's session`() {
        // `setsid` and `nohup` leave the parent as it is: only an exit re-parents.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let nohup = tree.add(701, at: 21, parent: agent, .nohup)
        tree.exec(nohup, .worker)

        let result = Fixture.resolve(nohup, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 1))
    }
}

@Suite("Terminal multiplexers")
struct TerminalMultiplexersTests {
    @Test func `an agent started inside a multiplexer is a session root, and its children are in its session`() {
        var tree = Tree()
        let server = tree.add(600, at: 10, parent: Tree.launchd, .tmux)
        let shell = tree.add(601, at: 11, parent: server, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let node = tree.add(701, at: 21, parent: agent, .node)

        let root = Fixture.resolve(agent, in: tree)
        let child = Fixture.resolve(node, in: tree)

        #expect(root.actor == Fixture.session(agent))
        #expect(root.link == .itself)
        #expect(child.actor == Fixture.session(agent))
        #expect(child.link == .ancestor(depth: 1))
    }

    @Test func `commands in a multiplexer an agent started are in its session through the remembered server`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let client = tree.add(701, at: 21, parent: agent, .tmux)
        let server = tree.add(702, at: 22, parent: client, .tmux)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(server, in: tree.snapshot, memory: &memory)

        // The client exits and the server is handed to launchd. A shell in it runs a command.
        tree.remove(client)
        tree.reparent(server, to: Tree.launchd)
        let inner = tree.add(703, at: 23, parent: server, .zsh)
        let curl = tree.add(704, at: 24, parent: inner, .curl)
        let result = Fixture.resolver.resolve(curl, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .remembered)
        #expect(result.strength == .remembered)
    }

    @Test func `a person's command in a third-party multiplexer is not called macOS`() {
        var tree = Tree()
        let server = tree.add(600, at: 10, parent: Tree.launchd, .tmux)
        let shell = tree.add(601, at: 11, parent: server, .zsh)
        let curl = tree.add(602, at: 12, parent: shell, .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == Fixture.program(.curl))
        #expect(result.walkEnd == .launchd)
        #expect(result.strength == .observed)
    }
}

@Suite("PID reuse")
struct PIDReuseTests {
    @Test func `a parent whose pid now belongs to a newer agent lends that agent nothing`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        // The child's recorded parent (pid 900, started at 5 s) is gone; pid 900 now runs an agent.
        tree.add(900, at: 50, parent: shell, .agent)
        let child = tree.add(800, at: 30, parent: Tree.key(900, at: 5), .curl)

        let result = Fixture.resolve(child, in: tree)

        #expect(result.walkEnd == .parentGone)
        #expect(result.actor == Fixture.program(.curl))
        #expect(result.strength == .incomplete)
    }

    @Test func `a parent key read after the pid was reused started after the child and is refused`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let newcomer = tree.add(900, at: 50, parent: shell, .agent)
        let child = tree.add(800, at: 30, parent: newcomer, .curl)

        let result = Fixture.resolve(child, in: tree)

        #expect(result.walkEnd == .parentNotOlder)
        #expect(result.actor == Fixture.program(.curl))
        #expect(result.strength == .incomplete)
    }

    @Test func `a remembered process's pid, used again, is a new process`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(800, at: 30, parent: agent, .curl)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(curl, in: tree.snapshot, memory: &memory)

        tree.remove(curl)
        let successor = tree.add(800, at: 90, parent: Tree.launchd, .worker)
        let result = Fixture.resolver.resolve(successor, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.program(.worker))
        #expect(result.link == .itself)
        #expect(result.strength == .observed)
    }
}

@Suite("A process that outlives its session")
struct ProcessOutlivingItsSessionTests {
    /// An agent started a multiplexer; the client exited and launchd took the server over; then the agent
    /// exited. The memory saw the server while the agent ran.
    struct ServerOutlivingItsAgent {
        var tree = Tree()
        var agent: ProcessKey
        var server: ProcessKey
        var memory = AttributionMemory()

        init() {
            let shell = Fixture.terminalShell(in: &tree)
            agent = tree.add(700, at: 20, parent: shell, .agent)
            let client = tree.add(701, at: 21, parent: agent, .tmux)
            server = tree.add(702, at: 22, parent: client, .tmux)
            _ = Fixture.resolver.resolve(server, in: tree.snapshot, memory: &memory)

            tree.remove(client, agent)
            tree.reparent(server, to: Tree.launchd)
        }
    }

    @Test func `a descendant forked after the root exited is still in the session, on remembered evidence`() {
        var fixture = ServerOutlivingItsAgent()
        let shell = fixture.tree.add(703, at: 60, parent: fixture.server, .zsh)
        let curl = fixture.tree.add(704, at: 61, parent: shell, .curl)

        let result = Fixture.resolver.resolve(curl, in: fixture.tree.snapshot, memory: &fixture.memory)

        #expect(result.actor == Fixture.session(fixture.agent))
        #expect(result.link == .remembered)
        #expect(result.strength == .remembered)
    }

    @Test func `the answer and the table together say the session's root has exited`() throws {
        var fixture = ServerOutlivingItsAgent()
        let curl = fixture.tree.add(704, at: 61, parent: fixture.server, .curl)
        let snapshot = fixture.tree.snapshot

        let result = Fixture.resolver.resolve(curl, in: snapshot, memory: &fixture.memory)
        let root = try #require(result.session)

        #expect(snapshot.isRunning(root.process) == false)
        #expect(snapshot.isRunning(fixture.server))
        #expect(snapshot.isRunning(curl))
    }

    @Test func `a root whose record is kept after it exited is not running`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let server = tree.add(701, at: 21, parent: agent, .tmux)
        tree.markExited(agent, at: 50)
        let snapshot = tree.snapshot

        let result = Fixture.resolve(server, in: tree)

        #expect(result.session?.process == agent)
        #expect(snapshot.isRunning(agent) == false)
        #expect(snapshot.isRunning(Tree.key(999, at: 50)) == false)
    }

    @Test func `a straggler first resolved after its root exited takes the root's remembered session`() {
        // A language server the agent started is resolved only after the agent has gone.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        let server = tree.add(701, at: 21, parent: agent, .node)
        tree.remove(agent)
        let result = Fixture.resolver.resolve(server, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.walkEnd == .remembered)
        #expect(result.strength == .remembered)
    }

    @Test func `with nothing remembered, a straggler handed to launchd joins no ended session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let server = tree.add(701, at: 21, parent: Tree.launchd, .node)
        tree.remove(agent)

        let result = Fixture.resolve(server, in: tree)

        #expect(result.session == nil)
        #expect(result.actor == Fixture.program(.node))
    }
}
