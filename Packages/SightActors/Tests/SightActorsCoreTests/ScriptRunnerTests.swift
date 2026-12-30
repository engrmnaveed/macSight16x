// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

/// Which kind of runner a program is, from its file's name: the same names and the same cases as the rule that refuses
/// them in a registry's path rule (`InterpreterCases`), now told apart by kind.
@Suite("Shells, interpreters and launchers by their file's name")
struct ScriptRunnerTests {
    static func runner(_ path: String) -> ScriptRunner? {
        ScriptRunner(programAt: ObservedString(path))
    }

    @Test func `the three lists share no name, and together are the list the registry refuses`() {
        let lists = [RegistryText.shells, RegistryText.runtimes, RegistryText.launchers]
        #expect(lists.map(\.count).reduce(0, +) == RegistryText.interpreters.count)
        #expect(lists.reduce(into: Set()) { $0.formUnion($1) } == RegistryText.interpreters)
    }

    @Test(arguments: InterpreterCases.listed)
    func `every listed name is a runner in any folder, in any letter case`(_ name: String) {
        let found = Self.runner("/opt/example/bin/\(name)")
        #expect(found != nil)
        #expect(Self.runner("/bin/\(name.uppercased())") == found)
    }

    @Test(arguments: InterpreterCases.withVersion)
    func `a listed name with a version is a runner`(_ name: String) {
        #expect(Self.runner("/opt/example/bin/\(name)") != nil)
    }

    @Test(arguments: InterpreterCases.reading)
    func `a name that only contains a listed name is not a runner`(_ name: String) {
        #expect(Self.runner("/opt/example/bin/\(name)") == nil)
    }

    @Test(arguments: [
        ("/bin/zsh", ScriptRunner.shell),
        ("/bin/sh", .shell),
        ("/opt/example/bin/bash-5.2", .shell),
        ("/opt/example/bin/pwsh-preview-7.5", .shell),
        ("/opt/example/bin/fish", .shell),
        ("/opt/example/bin/python3.13", .interpreter),
        ("/opt/example/Python.app/Contents/MacOS/Python", .interpreter),
        ("/opt/example/bin/node-22", .interpreter),
        ("/usr/bin/osascript", .interpreter),
        ("/usr/bin/env", .launcher),
        ("/usr/bin/sudo", .launcher),
        ("/opt/example/bin/busybox1.36", .launcher),
    ])
    func `a runner is a shell, an interpreter or a launcher`(path: String, kind: ScriptRunner) {
        #expect(Self.runner(path) == kind)
    }

    @Test(arguments: ["", "/", "/bin/", "/opt/zsh/tool", "/opt/example/bin/zsh/", "/opt/example/bin/zśh"])
    func `only the file's own name counts, and a path with no file name is no runner`(_ path: String) {
        #expect(Self.runner(path) == nil)
    }

    /// A program by its file's name and its signature, and what it is.
    struct Signed: CustomTestStringConvertible, Sendable {
        var testDescription: String
        var file = "example-helper"
        var signing: Observed<SigningIdentity>
        var kind: ScriptRunner?
    }

    @Test(arguments: [
        Signed(testDescription: "its file's name says it", file: "zsh", signing: Record.signing(), kind: .shell),
        Signed(testDescription: "both do", file: "zsh", signing: Record.signing(id: "node"), kind: .shell),
        Signed(testDescription: "not read yet", file: "node", signing: .unknown(.notReported), kind: .interpreter),
        Signed(testDescription: "signed as node", signing: Record.signing(id: "node"), kind: .interpreter),
        Signed(testDescription: "signed as python3", signing: Record.signing(id: "python3"), kind: .interpreter),
        Signed(testDescription: "signed as a shell", signing: Record.signing(id: "bash"), kind: .shell),
        Signed(testDescription: "signed as a launcher", signing: Record.signing(id: "env"), kind: .launcher),
        Signed(testDescription: "neither says it", signing: Record.signing()),
        Signed(testDescription: "no signature read", signing: .unknown(.notReported)),
        Signed(testDescription: "nobody signed it", signing: .known(.ofNobody)),
        // Anyone can write an identifier into these.
        Signed(testDescription: "ad hoc", signing: Record.signing(id: "node", adHoc: true)),
        Signed(testDescription: "no anchor", signing: Record.signing(id: "node", validity: .validWithoutAppleAnchor)),
        Signed(testDescription: "not checked", signing: Record.signing(id: "node", validity: .notChecked)),
    ])
    func `a program is a runner by its file's name, or by what a trusted signature calls it`(_ row: Signed) {
        let process = Record.at("/opt/example/bin/" + row.file, row.signing)
        #expect(ScriptRunner(of: process) == row.kind)
        // What hosts a session is known by the same two.
        let host = HostProcess(process: process.key, executablePath: process.executablePath, signing: process.signing)
        #expect(ScriptRunner(of: host) == row.kind)
    }

    @Test func `an identifier that was cut says nothing, and a trusted one is asked where the path is not known`() {
        let identity = { (id: ObservedString) in
            SigningIdentity(
                signingIdentifier: id, teamIdentifier: ObservedString("EXAMPLETM1"), isPlatformBinary: false,
                isAdHoc: false, validity: .anchoredToApple
            )
        }
        let cut = Record.process(signing: .known(identity(Record.truncated("node"))))
        let unseen = Record.process(
            path: .unknown(.notReported), signing: .known(identity(ObservedString("node")))
        )
        #expect(ScriptRunner(of: cut) == nil)
        #expect(ScriptRunner(of: unseen) == .interpreter)
    }

    @Test func `a path that was cut is no runner, since its file's name may be cut with it`() {
        let cut = ObservedString("/" + String(repeating: "a", count: ObservedString.byteLimit - 4) + "/sh" + "-agent")
        #expect(cut.isTruncated)
        #expect(cut.untrusted.hasSuffix("/sh"))
        #expect(ScriptRunner(programAt: cut) == nil)
    }
}
