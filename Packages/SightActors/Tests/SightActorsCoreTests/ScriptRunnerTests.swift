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

    @Test func `a path that was cut is no runner, since its file's name may be cut with it`() {
        let cut = ObservedString("/" + String(repeating: "a", count: ObservedString.byteLimit - 4) + "/sh" + "-agent")
        #expect(cut.isTruncated)
        #expect(cut.untrusted.hasSuffix("/sh"))
        #expect(ScriptRunner(programAt: cut) == nil)
    }
}
