// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

// The program a process runs, by itself, and the highest process of that program above it
// (docs/engineering/actors-and-agents.md §5, "The candidate"). Every program and path here is made up.

@Suite("The program a process runs, by itself")
struct OwnProgramTests {
    /// A command-line program no registry knows.
    static let tool = Program.team("/opt/example/bin/example-helper", id: "com.example.helper", team: "EXAMPLETM9")
    static let python = Program.team(
        "/opt/example/Python.app/Contents/MacOS/Python", id: "com.example.python", team: "EXAMPLETM3"
    )
    static let bundledNode = Program.team(
        "/Applications/Example Editor.app/Contents/Resources/bin/node", id: "com.example.node", team: "EXAMPLETM3"
    )

    static func top(of key: ProcessKey, in tree: Tree) -> ProcessKey? {
        OwnProgram.topProcess(of: key, in: tree.snapshot)?.key
    }

    @Test func `a program in a terminal is itself, though the resolver answers the terminal`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let tool = tree.add(700, at: 20, parent: shell, Self.tool)

        #expect(Fixture.resolve(tool, in: tree).actor == Fixture.app("/Applications/Example Terminal.app"))
        let record = tree.snapshot.process(tool)
        #expect(record.map(OwnProgram.actor(of:)) ==
            .program(path: ObservedString("/opt/example/bin/example-helper")))
        #expect(Self.top(of: tool, in: tree) == tool)
    }

    @Test func `an app's helper is the app, and its highest process is the app's own`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let helper = tree.add(451, at: 9, parent: editor, .editorHelper)
        let inner = tree.add(452, at: 10, parent: helper, .editorAgent)

        let record = tree.snapshot.process(inner)
        #expect(record.map(OwnProgram.actor(of:)) == Fixture.app("/Applications/Example Editor.app"))
        #expect(Self.top(of: inner, in: tree) == editor)
        #expect(Self.top(of: helper, in: tree) == editor)
        #expect(Self.top(of: editor, in: tree) == editor)
    }

    @Test func `an app's helper started through a shell still has the app as its highest process`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let shell = tree.add(451, at: 9, parent: editor, .zsh)
        let inner = tree.add(452, at: 10, parent: shell, .editorAgent)
        #expect(Self.top(of: inner, in: tree) == editor)
    }

    @Test func `another app above does not stand in for an app`() {
        var tree = Tree()
        let terminal = tree.add(450, at: 8, parent: Tree.launchd, .terminal)
        let shell = tree.add(451, at: 9, parent: terminal, .zsh)
        let editor = tree.add(452, at: 10, parent: shell, .editor)
        #expect(Self.top(of: editor, in: tree) == editor)
    }

    @Test func `an interpreter in a bundle of its own stands alone, each script by itself`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, Self.python)
        let inner = tree.add(701, at: 21, parent: outer, Self.python)
        #expect(Self.top(of: inner, in: tree) == inner)
        #expect(Self.top(of: outer, in: tree) == outer)
    }

    @Test func `an interpreter in an app's bundle stands alone, whoever started it, and is named by its path`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let byTheApp = tree.add(451, at: 9, parent: editor, Self.bundledNode)
        // A person's own script, run in the editor's terminal with the interpreter the editor ships.
        let editorsShell = tree.add(452, at: 10, parent: editor, .zsh)
        let inTheEditor = tree.add(453, at: 11, parent: editorsShell, Self.bundledNode)
        let shell = Fixture.terminalShell(in: &tree)
        let inATerminal = tree.add(700, at: 20, parent: shell, Self.bundledNode)
        for process in [byTheApp, inTheEditor, inATerminal] {
            #expect(Self.top(of: process, in: tree) == process)
            #expect(tree.snapshot.process(process).map(OwnProgram.actor(of:)) ==
                .program(path: ObservedString("/Applications/Example Editor.app/Contents/Resources/bin/node")))
        }
        // The app's own helper is still the app, also below its interpreter.
        let helper = tree.add(454, at: 12, parent: byTheApp, .editorHelper)
        #expect(Self.top(of: helper, in: tree) == editor)
    }

    @Test func `an interpreter in an app's bundle under another name is known by its signature, and stands alone`() {
        let path = "/Applications/Example Editor.app/Contents/Resources/bin/example-tool"
        for (identifier, isTheApp) in [("node", false), ("com.example.tool", true)] {
            var tree = Tree()
            let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
            let tool = tree.add(451, at: 9, parent: editor, .team(path, id: identifier, team: "EXAMPLETM3"))
            #expect(Self.top(of: tool, in: tree) == (isTheApp ? editor : tool))
            #expect(tree.snapshot.process(tool).map(OwnProgram.actor(of:)) == (isTheApp
                    ? Fixture.app("/Applications/Example Editor.app") : .program(path: ObservedString(path))))
        }
    }

    @Test func `the highest process of an app is never an interpreter in its bundle`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let node = tree.add(700, at: 20, parent: shell, Self.bundledNode)
        let helper = tree.add(701, at: 21, parent: node, .editorHelper)
        #expect(Self.top(of: helper, in: tree) == helper)
    }

    @Test func `another app in between does not hide the app above a helper`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let terminal = tree.add(451, at: 9, parent: editor, .terminal)
        let shell = tree.add(452, at: 10, parent: terminal, .zsh)
        let helper = tree.add(453, at: 11, parent: shell, .editorHelper)
        #expect(Self.top(of: helper, in: tree) == editor)
    }

    /// Two programs, and whether they are one app's and in one bundle.
    struct Pair: CustomTestStringConvertible, Sendable {
        let name: String
        let one: String
        let other: String
        let isSameApp: Bool
        let isInSameBundle: Bool

        var testDescription: String {
            name
        }
    }

    static let pairs = [
        Pair(
            name: "an app and its helper", one: "/Applications/Caf\u{E9}.app/Contents/MacOS/Caf\u{E9}",
            other: "/Applications/Caf\u{E9}.app/Contents/Helpers/Example", isSameApp: true, isInSameBundle: true
        ),
        Pair(
            name: "bundles of one name in two Unicode forms",
            one: "/Applications/Caf\u{E9}.app/Contents/MacOS/Example",
            other: "/Applications/Cafe\u{301}.app/Contents/MacOS/Example", isSameApp: false, isInSameBundle: false
        ),
        Pair(
            name: "bundles that differ in letter case", one: "/Applications/Example.app/Contents/MacOS/Example",
            other: "/Applications/example.app/Contents/MacOS/Example", isSameApp: false, isInSameBundle: false
        ),
        Pair(
            name: "an app and the interpreter in its bundle", one: "/Applications/Example.app/Contents/MacOS/Example",
            other: "/Applications/Example.app/Contents/Resources/node", isSameApp: false, isInSameBundle: true
        ),
        Pair(
            name: "an app and the shell in its bundle", one: "/Applications/Example.app/Contents/MacOS/Example",
            other: "/Applications/Example.app/Contents/Resources/bash", isSameApp: false, isInSameBundle: true
        ),
        Pair(
            name: "two programs with no bundle", one: "/opt/example/bin/one", other: "/opt/example/bin/one",
            isSameApp: false, isInSameBundle: false
        ),
    ]

    @Test(arguments: pairs)
    func `one app is one bundle, byte for byte, and no interpreter in it`(_ pair: Pair) throws {
        var tree = Tree()
        let one = tree.add(700, at: 20, parent: Tree.launchd, .team(pair.one, id: "com.example.one"))
        let other = tree.add(701, at: 21, parent: one, .team(pair.other, id: "com.example.two"))
        let records = try [#require(tree.snapshot.process(one)), #require(tree.snapshot.process(other))]
        for (first, second) in [(records[0], records[1]), (records[1], records[0])] {
            #expect(OwnProgram.isSameApp(first, as: second) == pair.isSameApp)
            #expect(OwnProgram.isInSameBundle(first, as: second) == pair.isInSameBundle)
        }
    }

    @Test func `two processes of one program with no bundle stand apart`() {
        var tree = Tree()
        let first = tree.add(700, at: 20, parent: Tree.launchd, Self.tool)
        let second = tree.add(701, at: 21, parent: first, Self.tool)
        #expect(Self.top(of: second, in: tree) == second)
    }

    @Test func `the walk follows the resolver's rules: a gone or younger parent and the limit on links end it`() {
        var tree = Tree()
        let gone = Tree.key(449, at: 7)
        let orphan = tree.add(450, at: 8, parent: gone, .editorHelper)
        #expect(Self.top(of: orphan, in: tree) == orphan)

        let younger = tree.add(460, at: 30, parent: Tree.launchd, .editor)
        let older = tree.add(461, at: 29, parent: younger, .editorHelper)
        #expect(Self.top(of: older, in: tree) == older)

        var chain = [tree.add(500, at: 40, parent: Tree.launchd, .editor)]
        for step in 1 ... Walk.linkLimit + 1 {
            chain.append(tree.add(500 + Int32(step), at: 40 + Int64(step), parent: chain[step - 1], .editorHelper))
        }
        #expect(Self.top(of: chain[Walk.linkLimit], in: tree) == chain[0])
        #expect(Self.top(of: chain[Walk.linkLimit + 1], in: tree) == chain[1])
    }

    @Test func `a process the table does not hold has none, and an unreadable program is not known`() {
        var tree = Tree()
        let unreadable = tree.add(700, at: 20, parent: Tree.launchd, .unreadable)
        #expect(Self.top(of: Tree.key(999, at: 9), in: tree) == nil)
        #expect(Self.top(of: unreadable, in: tree) == unreadable)
        #expect(tree.snapshot.process(unreadable).map(OwnProgram.actor(of:)) == .notKnown(.notReported))
    }
}
