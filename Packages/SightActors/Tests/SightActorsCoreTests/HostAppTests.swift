// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// The app that hosts a session, found by walking up from its root with the resolver's rules
// (docs/engineering/actors-and-agents.md §2, the host app; decision #60 e). Every path here is made up.

extension HostProcess {
    /// What the host walk records of a fixture process.
    init(_ key: ProcessKey, _ program: Program) {
        self.init(process: key, executablePath: program.path, signing: program.signing)
    }
}

@Suite("The app that hosts a session")
struct HostAppTests {
    @Test func `an agent started in a terminal window is hosted by the terminal app`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)

        let host = HostApp.find(above: agent, in: tree.snapshot)

        let terminal = HostProcess(Tree.key(500, at: 10), .terminal)
        #expect(host == .app(terminal, bundlePath: ObservedString("/Applications/Example Terminal.app")))
        #expect(host.appName == ObservedString("Example Terminal"))
    }

    @Test func `the nearest app above the root hosts it, and the root's own bundle does not count`() {
        // An agentic editor runs its agent helper, from the editor's bundle, and a shell in its agent terminal
        // runs a command-line agent.
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let editorAgent = tree.add(451, at: 9, parent: editor, .editorAgent)
        let shell = tree.add(452, at: 10, parent: editorAgent, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)

        let agentHost = HostApp.find(above: agent, in: tree.snapshot)
        let editorAgentHost = HostApp.find(above: editorAgent, in: tree.snapshot)

        let bundle = ObservedString("/Applications/Example Editor.app")
        #expect(agentHost == .app(HostProcess(editorAgent, .editorAgent), bundlePath: bundle))
        #expect(editorAgentHost == .app(HostProcess(editor, .editor), bundlePath: bundle))
        #expect(agentHost.appName == ObservedString("Example Editor"))
    }

    @Test func `an agent an app starts is hosted by that app, past the app's own agent session`() {
        // An assistant app the registry knows as an agent starts a command-line agent.
        var tree = Tree()
        let assistant = tree.add(470, at: 2, parent: Tree.launchd, .assistant)
        let agent = tree.add(700, at: 20, parent: assistant, .agent)

        let host = HostApp.find(above: agent, in: tree.snapshot)

        let bundle = ObservedString("/Applications/Example Assistant.app")
        #expect(host == .app(HostProcess(assistant, .assistant), bundlePath: bundle))
        #expect(host.appName == ObservedString("Example Assistant"))
    }

    @Test func `a root whose own parent is launchd is hosted by launchd, even when it is an app itself`() {
        var tree = Tree()
        let assistant = tree.add(470, at: 2, parent: Tree.launchd, .assistant)
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)

        #expect(HostApp.find(above: assistant, in: tree.snapshot) == .launchd)
        #expect(HostApp.find(above: agent, in: tree.snapshot) == .launchd)
        #expect(HostApp.launchd.appName == nil)
    }

    @Test func `with no app above the root, the host is the outermost program below launchd`() {
        // A terminal multiplexer's server, handed to launchd, runs a shell that runs an agent, which runs a
        // shell that runs another agent.
        var tree = Tree()
        let tmux = tree.add(600, at: 5, parent: Tree.launchd, .tmux)
        let shell = tree.add(601, at: 6, parent: tmux, .zsh)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: outer, .posixShell)
        let inner = tree.add(702, at: 22, parent: subshell, .otherAgent)

        let outerHost = HostApp.find(above: outer, in: tree.snapshot)
        let innerHost = HostApp.find(above: inner, in: tree.snapshot)

        #expect(outerHost == .program(HostProcess(tmux, .tmux)))
        #expect(innerHost == outerHost)
        #expect(outerHost.appName == nil)
    }

    @Test func `a program with no known path is no app, and can still be the outermost program`() {
        var tree = Tree()
        let unreadable = tree.add(600, at: 5, parent: Tree.launchd, .unreadable)
        let agent = tree.add(700, at: 20, parent: unreadable, .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .program(HostProcess(unreadable, .unreadable)))
    }
}

@Suite("When the host is not known")
struct HostNotKnownTests {
    @Test func `a root whose parent is not known says so`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: .unknown(.notCovered), .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentUnknown(.notCovered)))
    }

    @Test func `an ancestor whose parent is not known stops the walk before any app above it`() {
        var tree = Tree()
        let shell = tree.add(600, at: 5, parent: .unknown(.notReported), .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentUnknown(.notReported)))
    }

    @Test func `a parent gone from the table stops the walk, since an app may have been above it`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.key(650, at: 15), .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentGone))
    }

    @Test func `a parent that did not start before its child is not followed`() {
        // Pid 500 now runs a terminal that started after the agent: a reused pid, or a wall clock set back.
        var tree = Tree()
        tree.add(500, at: 30, parent: Tree.launchd, .terminal)
        let agent = tree.add(700, at: 20, parent: Tree.key(500, at: 30), .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentNotOlder))
    }

    @Test func `a parent below pid 2 other than launchd is not followed`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: ProcessKey(pid: 0, startMicroseconds: 0), .agent)

        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentUnknown(.notReported)))
    }

    @Test func `a root the table does not hold has no host to find`() {
        let tree = Tree()

        #expect(HostApp.find(above: Tree.key(700, at: 20), in: tree.snapshot) == .notKnown(.notInTable))
    }

    @Test func `records are found by their full key, never by pid alone`() {
        // The agent's parent, pid 500 started at 5 s, has exited; pid 500 now runs a terminal.
        var tree = Tree()
        tree.add(500, at: 10, parent: Tree.launchd, .terminal)
        let agent = tree.add(700, at: 20, parent: Tree.key(500, at: 5), .agent)
        let table = PidOnlyTable(snapshot: tree.snapshot)

        #expect(HostApp.find(above: agent, in: table) == .notKnown(.parentGone))
        #expect(HostApp.find(above: Tree.key(700, at: 21), in: table) == .notKnown(.notInTable))
    }

    @Test func `the walk orders processes as the table does`() {
        // The wall clock was set back: the terminal reads as newer than the agent it started. A table that
        // orders processes without the wall clock still leads to the terminal.
        var tree = Tree()
        let terminal = tree.add(500, at: 30, parent: Tree.launchd, .terminal)
        let agent = tree.add(700, at: 20, parent: terminal, .agent)

        let bundle = ObservedString("/Applications/Example Terminal.app")
        #expect(HostApp.find(above: agent, in: tree.snapshot) == .notKnown(.parentNotOlder))
        #expect(HostApp.find(above: agent, in: OrderedTable(tree)) == .app(
            HostProcess(terminal, .terminal),
            bundlePath: bundle
        ))
    }
}

@Suite("How far the host walk goes")
struct HostWalkLimitTests {
    /// A root `links` parent links below `top`, which launchd started, with shells between them.
    struct HostLine {
        var tree = Tree()
        var top: ProcessKey
        var root: ProcessKey

        init(top program: Program, links: Int) {
            top = tree.add(500, at: 1, parent: Tree.launchd, program)
            var parent = top
            for step in 1 ..< links {
                parent = tree.add(Int32(1000 + step), at: Int64(1 + step), parent: parent, .posixShell)
            }
            root = tree.add(700, at: 100, parent: parent, .agent)
        }
    }

    @Test func `an app 32 links up hosts the root, and one 33 links up is past the limit`() {
        let within = HostLine(top: .terminal, links: 32)
        let beyond = HostLine(top: .terminal, links: 33)

        #expect(LineageResolver<FixtureRecognizer>.depthLimit == 32)
        #expect(HostApp.find(above: within.root, in: within.tree.snapshot) == .app(
            HostProcess(within.top, .terminal),
            bundlePath: ObservedString("/Applications/Example Terminal.app")
        ))
        #expect(HostApp.find(above: beyond.root, in: beyond.tree.snapshot) == .notKnown(.depthLimit))
    }

    @Test func `with no app, launchd 32 links up gives the outermost program, and 33 links up does not`() {
        let within = HostLine(top: .tmux, links: 32)
        let beyond = HostLine(top: .tmux, links: 33)

        #expect(HostApp.find(above: within.root, in: within.tree.snapshot) == .program(HostProcess(
            within.top,
            .tmux
        )))
        #expect(HostApp.find(above: beyond.root, in: beyond.tree.snapshot) == .notKnown(.depthLimit))
    }
}

@Suite("How a host app is named")
struct HostAppNameTests {
    static func name(ofAppAt path: String) -> ObservedString? {
        var tree = Tree()
        let app = tree.add(500, at: 10, parent: Tree.launchd, .team(path, id: "com.example.tool", team: "EXAMPLETM9"))
        let agent = tree.add(700, at: 20, parent: app, .agent)
        return HostApp.find(above: agent, in: tree.snapshot).appName
    }

    @Test(arguments: [
        ("/Applications/Example Terminal.app/Contents/MacOS/Example Terminal", "Example Terminal"),
        ("/System/Applications/Utilities/Example Terminal.app/Contents/MacOS/Example Terminal", "Example Terminal"),
        // The letter case of the extension is not the name's.
        ("/Applications/Example Tool.APP/Contents/MacOS/Example Tool", "Example Tool"),
        ("/Applications/Example Tool.aPp/Contents/MacOS/Example Tool", "Example Tool"),
        // A helper app inside another is named by the outermost bundle.
        (
            "/Applications/Example Editor.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper",
            "Example Editor"
        ),
        // A dot inside the name stays.
        ("/Applications/Example.Tool.app/Contents/MacOS/Example", "Example.Tool"),
        ("/Users/Shared/Ëxample Tööl.app/Contents/MacOS/Example", "Ëxample Tööl"),
        // A name of one space is what was observed.
        ("/opt/example/ .app/Contents/MacOS/Example", " "),
        // Names that read as path components, or hold control characters, are kept as observed (review H7).
        ("/opt/example/..app/Contents/MacOS/Example", "."),
        ("/opt/example/...app/Contents/MacOS/Example", ".."),
        ("/opt/example/Ex\nam\u{0}ple.app/Contents/MacOS/Example", "Ex\nam\u{0}ple"),
    ])
    func `the app is named by its bundle folder's name without the extension`(path: String, name: String) {
        #expect(Self.name(ofAppAt: path) == ObservedString(name))
    }

    @Test func `a host made by hand with a path that names no bundle is named by its last component, whole`() {
        let process = HostProcess(Tree.key(500, at: 10), .tmux)

        #expect(HostApp.app(process, bundlePath: ObservedString("/opt/example/Example Tool")).appName == ObservedString(
            "Example Tool"
        ))
        #expect(HostApp.app(process, bundlePath: ObservedString(".app")).appName == ObservedString(".app"))
        #expect(HostApp.app(process, bundlePath: ObservedString("")).appName == ObservedString(""))
    }

    @Test func `a name is kept as observed, direction marks and all, for the display function to deal with`() {
        // A right-to-left override that would make the name read as something else. The host walk does not
        // clean it: names are shown only through SightCore's display function for observed text.
        let tricky = "Example\u{202E}lanimreT"
        let name = Self.name(ofAppAt: "/Applications/\(tricky).app/Contents/MacOS/Example")

        #expect(name == ObservedString(tricky))
        #expect(name?.untrusted.utf8.elementsEqual(tricky.utf8) == true)
    }
}

@Suite("A host as a value")
struct HostAppValueTests {
    @Test func `every kind of host survives coding`() throws {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let app = HostApp.find(above: agent, in: tree.snapshot)
        let hosts: [HostApp] = [
            app,
            .launchd,
            .program(HostProcess(Tree.key(600, at: 5), .tmux)),
            .program(HostProcess(Tree.key(601, at: 5), .unreadable)),
            .notKnown(.parentUnknown(.notCovered)),
            .notKnown(.depthLimit),
        ]

        for host in hosts {
            #expect(try Coding.throughJSON(host) == host)
            #expect(try Coding.throughPropertyList(host) == host)
        }
    }

    @Test func `the same table gives the same host, and finding it changes nothing`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let table = tree.snapshot

        let first = HostApp.find(above: agent, in: table)
        let second = HostApp.find(above: agent, in: table)

        #expect(first == second)
        #expect(table == tree.snapshot)
    }
}
