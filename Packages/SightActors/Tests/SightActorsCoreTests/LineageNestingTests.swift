// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("Sessions started inside sessions")
struct SessionNestingTests {
    @Test func `a program matched by path alone inside an agent's session carries the session it was started in`() {
        // The agent runs a shell, which replaces itself with an ad hoc program at a path another agent's
        // path rule names, in a folder the person can write to.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let subshell = tree.add(701, at: 21, parent: agent, .posixShell)
        tree.exec(subshell, .pathAgent)
        let curl = tree.add(702, at: 22, parent: subshell, .curl)

        let root = Fixture.resolve(subshell, in: tree)
        let child = Fixture.resolve(curl, in: tree)

        let expected = Fixture.session(
            subshell,
            FixtureRecognizer.pathAgent,
            rule: .executablePath,
            inside: [Fixture.outer(agent)]
        )
        #expect(root.actor == expected)
        #expect(child.actor == expected)
        #expect(child.session?.enclosing.first?.agent == FixtureRecognizer.exampleAgent)
        #expect(child.session?.enclosing.first?.rule == .codeSignature)
    }

    @Test func `an agent started in an agentic editor's terminal is its own session, inside the editor's`() {
        var tree = Tree()
        let editor = tree.add(450, at: 8, parent: Tree.launchd, .editor)
        let editorAgent = tree.add(451, at: 9, parent: editor, .editorAgent)
        let shell = tree.add(452, at: 10, parent: editorAgent, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(701, at: 21, parent: agent, .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == Fixture.session(
            agent,
            inside: [Fixture.outer(editorAgent, FixtureRecognizer.editorAgent)]
        ))
        #expect(result.session?.isNested == true)
        #expect(result.link == .ancestor(depth: 1))
    }

    @Test func `an agent run inside its own agent's session is no new session, so it nests nothing`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let outer = tree.add(700, at: 20, parent: shell, .agent)
        let inner = tree.add(701, at: 21, parent: outer, .agent)

        #expect(Fixture.resolve(inner, in: tree).actor == Fixture.session(outer))
        #expect(Fixture.resolve(inner, in: tree).session?.isNested == false)
    }

    @Test func `sessions nested past the limit keep the outermost and the nearest, and count the rest`() throws {
        // Two agents alternate, so each starts a session inside the one before.
        var tree = Tree()
        var parent = Tree.launchd
        var roots: [ProcessKey] = []
        for level in 0 ..< 6 {
            let program: Program = level.isMultiple(of: 2) ? .agent : .otherAgent
            parent = tree.add(Int32(700 + level), at: Int64(20 + level), parent: parent, program)
            roots.append(parent)
        }
        let leaf = tree.add(800, at: 40, parent: parent, .curl)

        let session = try #require(Fixture.resolve(leaf, in: tree).session)

        #expect(SessionRoot.enclosingLimit == 4)
        #expect(session.process == roots[5])
        #expect(session.enclosing.map(\.process) == [roots[0], roots[2], roots[3], roots[4]])
        #expect(session.enclosingLeftOut == 1)
    }

    @Test func `a nested session survives coding with what it was started inside`() throws {
        let root = SessionRoot(
            process: Tree.key(701, at: 21),
            agent: FixtureRecognizer.pathAgent,
            rule: .executablePath,
            enclosing: [Fixture.outer(Tree.key(700, at: 20))],
            enclosingLeftOut: 2
        )

        #expect(try Coding.throughJSON(root) == root)
        #expect(try Coding.throughPropertyList(root) == root)
    }
}
