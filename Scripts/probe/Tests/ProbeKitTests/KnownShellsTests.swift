// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct KnownShellsTests {
    private static let shellsAndInterpreters = [
        "/opt/example/bin/zsh", "/bin/sh", "/opt/example/bin/bash", "/opt/example/bin/fish",
        "/opt/example/bin/node", "/opt/example/bin/python3", "/opt/example/bin/python3.12",
        "/opt/example/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python",
        "/opt/example/bin/ruby3.3", "/opt/example/bin/perl5.38.2", "/opt/example/bin/bash-5.2",
        "/opt/example/bin/bun", "/opt/example/bin/deno", "/opt/example/bin/pwsh", "/opt/example/bin/java",
        "/opt/example/bin/osascript", "/opt/example/bin/NODE",
    ]

    private static let other = [
        "/opt/example/bin/example-agent", "/opt/example/bin/bashful", "/opt/example/bin/zshrc",
        "/opt/example/bin/node-gyp", "/opt/example/bin/pythonista", "/opt/example/bin/ssh",
        "/opt/example/bash/agent", "/opt/example/node/agent", "/opt/example/bin/", "", "/", "/opt/example/bin/3.12",
    ]

    @Test(arguments: shellsAndInterpreters)
    func `a known shell or interpreter is recognized by its file name`(path: String) {
        #expect(KnownShells.isShellOrInterpreter(path: path))
    }

    @Test(arguments: other)
    func `other programs are not`(path: String) {
        #expect(!KnownShells.isShellOrInterpreter(path: path))
    }

    @Test func `the list is in lower case and has no version numbers, so that every name can be reached`() {
        for name in KnownShells.names {
            #expect(name == name.lowercased())
            #expect(KnownShells.isShellOrInterpreter(path: "/opt/example/bin/\(name)"))
        }
    }
}
