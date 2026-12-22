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

    @Test func `an interpreter an app brings with it is the app's, and alone when the app did not start it`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let inside = tree.add(451, at: 9, parent: editor, Self.bundledNode)
        let shell = Fixture.terminalShell(in: &tree)
        let outside = tree.add(700, at: 20, parent: shell, Self.bundledNode)
        #expect(Self.top(of: inside, in: tree) == editor)
        #expect(Self.top(of: outside, in: tree) == outside)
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
