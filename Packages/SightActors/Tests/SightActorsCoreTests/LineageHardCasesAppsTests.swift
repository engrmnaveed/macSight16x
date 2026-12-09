// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// The rows of the table "What makes lineage hard" in docs/engineering/actors-and-agents.md §2 that are about
// apps and sandboxes. The rows about the process tree are in LineageHardCasesTests.swift.

@Suite("Agent sandbox with a network proxy")
struct AgentSandboxTests {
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

@Suite("Containers and VMs")
struct ContainersAndVMsTests {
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

@Suite("IDE agents")
struct IDEAgentsTests {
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

@Suite("Agentic browsers and extensions")
struct AgenticBrowsersAndExtensionsTests {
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

@Suite("Remote agents over SSH")
struct RemoteAgentsOverSSHTests {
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

@Suite("An app run from a randomized location")
struct AppAtRandomizedLocationTests {
    /// Where macOS might run a downloaded app it has not yet let stay in place. Made up.
    static let temporaryBundle =
        "/private/var/folders/zz/example0000/T/AppTranslocation/00000000-0000-4000-8000-000000000000/d/Example Tool.app"

    static let tool = Program.team(
        temporaryBundle + "/Contents/MacOS/Example Tool",
        id: "com.example.tool",
        team: "EXAMPLETM9"
    )

    @Test func `the bundle path is the temporary folder, which says where it ran and not what it is`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let tool = tree.add(600, at: 40, parent: shell, Self.tool)

        let result = Fixture.resolve(tool, in: tree)

        #expect(result.actor == Fixture.app(Self.temporaryBundle))
        #expect(result.link == .itself)
    }

    @Test func `the same app from two locations is two locations`() {
        var tree = Tree()
        let moved = Program.team(
            "/Applications/Example Tool.app/Contents/MacOS/Example Tool",
            id: "com.example.tool",
            team: "EXAMPLETM9"
        )
        let first = tree.add(600, at: 40, parent: Tree.launchd, Self.tool)
        let second = tree.add(601, at: 41, parent: Tree.launchd, moved)

        #expect(Fixture.resolve(first, in: tree).actor == Fixture.app(Self.temporaryBundle))
        #expect(Fixture.resolve(second, in: tree).actor == Fixture.app("/Applications/Example Tool.app"))
    }

    @Test func `an agent app run from a temporary folder is still recognized by its signature`() {
        var tree = Tree()
        let assistant = tree.add(
            470,
            at: 8,
            parent: Tree.launchd,
            .team(
                Self.temporaryBundle + "/Contents/MacOS/Example Assistant",
                id: "com.example.assistant",
                team: "EXAMPLETM8"
            )
        )

        let result = Fixture.resolve(assistant, in: tree)

        #expect(result.actor == Fixture.session(assistant, FixtureRecognizer.assistant))
        #expect(result.link == .itself)
    }
}
