// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("Fallbacks and not knowing")
struct FallbacksAndNotKnowingTests {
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

/// A platform app: part of macOS, in an app bundle. Made up.
extension Program {
    static let platformApp = platform(
        "/System/Applications/Example Utility.app/Contents/MacOS/Example Utility",
        id: "com.example.utility"
    )

    /// A platform program whose signature the provider found not valid.
    static let brokenPlatformTool = platformTool(.invalid)

    /// A platform program whose signature the provider checked this far.
    static func platformTool(_ validity: SignatureValidity) -> Program {
        Program(
            path: .known(ObservedString("/usr/bin/example-tool")),
            signing: .known(
                SigningIdentity(
                    signingIdentifier: ObservedString("com.example.tool"),
                    teamIdentifier: nil,
                    isPlatformBinary: true,
                    isAdHoc: false,
                    validity: validity
                )
            )
        )
    }
}

@Suite("The order of the fallbacks")
struct FallbackOrderTests {
    @Test func `the process's own bundle comes before the responsible process's app`() {
        var tree = Tree()
        let browser = tree.add(480, at: 8, parent: Tree.launchd, .browser)
        let helper = tree.add(451, at: 9, parent: Tree.launchd, .editorHelper, responsible: browser)

        let result = Fixture.resolve(helper, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Editor.app"))
        #expect(result.link == .itself)
    }

    @Test func `the responsible process comes before the nearest app on the chain`() {
        var tree = Tree()
        let browser = tree.add(480, at: 8, parent: Tree.launchd, .browser)
        let shell = Fixture.terminalShell(in: &tree)
        let worker = tree.add(600, at: 40, parent: shell, .worker, responsible: browser)

        let result = Fixture.resolve(worker, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Browser.app"))
        #expect(result.link == .responsibleProcess(browser))
    }

    @Test func `a responsible process with no bundle names its program`() {
        var tree = Tree()
        let node = tree.add(470, at: 8, parent: Tree.launchd, .node)
        let fetcher = tree.add(471, at: 9, parent: Tree.launchd, .curl, responsible: node)

        let result = Fixture.resolve(fetcher, in: tree)

        #expect(result.actor == Fixture.program(.node))
        #expect(result.link == .responsibleProcess(node))
    }

    @Test func `the nearest app on the chain comes before macOS`() {
        var tree = Tree()
        let utility = tree.add(460, at: 8, parent: Tree.launchd, .platformApp, responsible: Tree.key(460, at: 8))
        let shell = tree.add(461, at: 9, parent: utility, .zsh, responsible: Tree.key(461, at: 9))

        let result = Fixture.resolve(shell, in: tree)

        #expect(result.actor == Fixture.app("/System/Applications/Example Utility.app"))
        #expect(result.link == .ancestor(depth: 1))
    }

    @Test func `the nearest app on the chain is chosen, not the farthest`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let editor = tree.add(450, at: 30, parent: shell, .editor)
        let git = tree.add(452, at: 31, parent: editor, .git)

        let result = Fixture.resolve(git, in: tree)

        #expect(result.actor == Fixture.app("/Applications/Example Editor.app"))
        #expect(result.link == .ancestor(depth: 1))
    }
}

@Suite("macOS")
struct MacOSFallbackTests {
    @Test func `a tool an agent detached, first seen under launchd, is macOS but may have been detached`() {
        // The agent double-forked curl; the middle process was never seen, and curl was handed to launchd.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(702, at: 22, parent: Tree.launchd, .curl)

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == .system)
        #expect(result.strength == .incomplete)
        #expect(result.whyIncomplete == .mayHaveBeenDetached(.notReported(.notCovered)))
    }

    @Test func `a detached tool that disclaims responsibility reads as macOS, observed: the stated limit`() {
        // Only seeing processes from their start closes this (Endpoint Security, from M5).
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(700, at: 20, parent: shell, .agent)
        let curl = tree.add(702, at: 22, parent: Tree.launchd, .curl, responsible: Tree.key(702, at: 22))

        let result = Fixture.resolve(curl, in: tree)

        #expect(result.actor == .system)
        #expect(result.strength == .observed)
    }

    @Test func `a platform program whose signature is not valid is not macOS`() {
        var tree = Tree()
        let tool = tree.add(470, at: 8, parent: Tree.launchd, .brokenPlatformTool, responsible: Tree.key(470, at: 8))

        #expect(Fixture.resolve(tool, in: tree).actor == Fixture.program(.brokenPlatformTool))
    }

    @Test(arguments: [SignatureValidity.notChecked, .invalid, .validWithoutAppleAnchor])
    func `a platform program whose signature was not shown to lead to Apple is not macOS`(validity: SignatureValidity) {
        // A signature counts only when its check was anchored to Apple (M2-05): a certificate anyone can make
        // passes a check with no requirement.
        let program = Program.platformTool(validity)
        var tree = Tree()
        let tool = tree.add(470, at: 8, parent: Tree.launchd, program, responsible: Tree.key(470, at: 8))

        #expect(Fixture.resolve(tool, in: tree).actor == Fixture.program(program))
    }

    @Test func `a platform program anchored to Apple is macOS`() {
        var tree = Tree()
        let tool = tree.add(
            470,
            at: 8,
            parent: Tree.launchd,
            .platformTool(.anchoredToApple),
            responsible: Tree.key(470, at: 8)
        )

        #expect(Fixture.resolve(tool, in: tree).actor == .system)
    }

    @Test func `a chain with an invalid platform signature above is not macOS`() {
        var tree = Tree()
        let tool = tree.add(470, at: 8, parent: Tree.launchd, .brokenPlatformTool)
        let curl = tree.add(471, at: 9, parent: tool, .curl, responsible: Tree.key(471, at: 9))

        #expect(Fixture.resolve(curl, in: tree).actor == Fixture.program(.curl))
    }
}
