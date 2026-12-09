// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// One suite for each row of the table "What makes lineage hard" in docs/engineering/actors-and-agents.md §2.

struct `Short-lived children` {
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
        let sh = tree.add(701, at: 21, parent: agent, .sh)
        let git = tree.add(702, at: 22, parent: sh, .git)
        let remote = tree.add(703, at: 23, parent: git, .gitRemote)

        let result = Fixture.resolve(remote, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 3))
        #expect(result.strength == .observed)
    }
}

struct `Re-parenting` {
    @Test func `a worker resolved before its shell exited stays in the session under launchd`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let sh = tree.add(701, at: 21, parent: agent, .sh)
        let worker = tree.add(702, at: 22, parent: sh, .worker)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(worker, in: tree.snapshot, memory: &memory)

        // The shell exits; a provider that reads the parent now sees launchd.
        tree.remove(sh)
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
        let sh = tree.add(701, at: 21, parent: agent, .sh)
        var memory = AttributionMemory()
        _ = Fixture.resolver.resolve(sh, in: tree.snapshot, memory: &memory)

        // The scanner recorded the worker's parent at first sight; the shell is gone by the time it is resolved.
        let worker = tree.add(702, at: 22, parent: sh, .worker)
        tree.remove(sh)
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

struct `Terminal multiplexers` {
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

struct `Agent sandbox with a network proxy` {
    @Test func `traffic that leaves through the agent's proxy is the agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let proxy = tree.add(701, at: 21, parent: agent, .agentProxy)
        let tool = tree.add(702, at: 22, parent: agent, .node)

        let throughProxy = Fixture.resolve(proxy, in: tree)
        let sandboxedTool = Fixture.resolve(tool, in: tree)

        // The proxy's traffic is the agent's: the answer names the session and no tool.
        #expect(throughProxy.actor == Fixture.session(agent))
        #expect(throughProxy.link == .ancestor(depth: 1))
        #expect(sandboxedTool.actor == Fixture.session(agent))
    }

    @Test func `an agent that is its own proxy is the session root`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)

        let result = Fixture.resolve(agent, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .itself)
        #expect(result.strength == .observed)
    }
}

struct `Containers and VMs` {
    static let runtimeBundle = "/Applications/Example Containers.app"

    @Test func `the runtime's networking process is the runtime, not the agent that asked for a container`() {
        var tree = Tree()
        let runtime = tree.add(400, at: 5, parent: Tree.launchd, .containers)
        let networking = tree.add(401, at: 6, parent: runtime, .containersNetworking)
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let cli = tree.add(701, at: 21, parent: agent, .containersCLI)

        let traffic = Fixture.resolve(networking, in: tree)
        let command = Fixture.resolve(cli, in: tree)

        #expect(traffic.actor == Fixture.app(Self.runtimeBundle))
        #expect(traffic.link == .itself)
        #expect(command.actor == Fixture.session(agent))
    }

    @Test func `a runtime helper that launchd started is the runtime`() {
        var tree = Tree()
        let networking = tree.add(401, at: 6, parent: Tree.launchd, .containersNetworking)

        let result = Fixture.resolve(networking, in: tree)

        #expect(result.actor == Fixture.app(Self.runtimeBundle))
        #expect(result.walkEnd == .launchd)
    }
}

struct `IDE agents` {
    static let editorBundle = "/Applications/Example Editor.app"

    @Test func `an agent helper the registry can tell apart starts a session, and its tools join it`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let helper = tree.add(451, at: 9, parent: editor, .editorAgent)
        let git = tree.add(452, at: 30, parent: helper, .git)

        let root = Fixture.resolve(helper, in: tree)
        let tool = Fixture.resolve(git, in: tree)

        #expect(root.actor == Fixture.session(helper, FixtureRecognizer.editorAgent))
        #expect(root.link == .itself)
        #expect(tool.actor == Fixture.session(helper, FixtureRecognizer.editorAgent))
        #expect(tool.link == .ancestor(depth: 1))
    }

    @Test func `the editor's other helpers are the editor`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let helper = tree.add(453, at: 9, parent: editor, .editorHelper)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == Fixture.app(Self.editorBundle))
        #expect(result.link == .itself)
    }

    @Test func `a tool the editor itself runs is the editor`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let git = tree.add(454, at: 30, parent: editor, .git)

        let result = Fixture.resolve(git, in: tree)

        #expect(result.actor == Fixture.app(Self.editorBundle))
        #expect(result.link == .ancestor(depth: 1))
        #expect(result.strength == .observed)
    }
}

struct `Agentic browsers and extensions` {
    static let browserBundle = "/Applications/Example Browser.app"

    @Test func `a browser's helpers are the browser, never a session`() {
        var tree = Tree()
        let browser = tree.add(480, at: 8, parent: Tree.launchd, .browser)
        let helper = tree.add(481, at: 9, parent: browser, .browserHelper)

        #expect(Fixture.resolve(browser, in: tree).actor == Fixture.app(Self.browserBundle))
        #expect(Fixture.resolve(helper, in: tree).actor == Fixture.app(Self.browserBundle))
    }

    @Test func `a browser an agent runs as its own child is in the agent's session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let browser = tree.add(701, at: 21, parent: agent, .browser)
        let helper = tree.add(702, at: 22, parent: browser, .browserHelper)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.link == .ancestor(depth: 2))
    }

    @Test func `a browser launchd opens while an agent runs is not in its session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(700, at: 20, parent: shell, .agent)
        let browser = tree.add(701, at: 21, parent: Tree.launchd, .browser)

        let result = Fixture.resolve(browser, in: tree)

        #expect(result.actor == Fixture.app(Self.browserBundle))
        #expect(result.walkEnd == .launchd)
    }
}

struct `Remote agents over SSH` {
    @Test func `ssh run from a terminal window is the terminal app, not an agent`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let ssh = tree.add(600, at: 40, parent: shell, .ssh)

        let result = Fixture.resolve(ssh, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Terminal.app"))
        #expect(result.link == .ancestor(depth: 3))
    }

    @Test func `ssh run by a local agent is in that agent's session, and nothing names the remote side`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let ssh = tree.add(701, at: 40, parent: agent, .ssh)

        let result = Fixture.resolve(ssh, in: tree)

        #expect(result.actor == Fixture.session(agent))
        #expect(result.process == ssh)
    }
}

struct `PID reuse` {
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
