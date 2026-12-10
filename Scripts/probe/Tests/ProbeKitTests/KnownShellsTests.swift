// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct KnownShellsTests {
    // The three tables below are the cases the registry pins as well (`InterpreterCases` in
    // `Packages/SightActors/Tests/SightActorsCoreTests/RegistryInterpreterTests.swift`), the same cases in the same
    // words. This package and that one share no source, so each keeps its own list and its own copy of the tables.
    // A name added to one list is added to the other and to both tables, or one of the two tests fails.

    /// Every name on the list, in lower case.
    private static let listed = [
        // Shells.
        "sh", "ash", "bash", "zsh", "dash", "ksh", "mksh", "tcsh", "csh", "fish", "nu", "nushell", "pwsh",
        "pwsh-preview", "powershell", "xonsh", "elvish", "yash", "oksh",
        // Interpreters and runtimes.
        "node", "nodejs", "deno", "bun", "tsx", "python", "pythonw", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "tclsh", "wish", "expect", "osascript", "java", "jshell", "rscript", "r", "julia", "swift", "dotnet", "erl",
        "escript", "elixir", "guile", "racket", "sbcl", "awk", "gawk", "electron", "qjs", "jsc", "wasmtime",
        // Launchers, and a program that is many.
        "env", "sudo", "xargs", "nohup", "npx", "bunx", "pipx", "uvx", "busybox",
    ]

    /// Names that are a listed name and then a digit and anything after it, or a version, in any letter case.
    private static let withVersion = [
        "python3", "Python3", "python3.12", "python3.13t", "python3t", "python3-intel64", "python3.12-intel64",
        "PYTHON3.13T", "python3x", "bash-5.2", "node-22", "perl5.34", "lua5.4", "luajit-2.1.0-beta3", "pwsh-preview7",
        "pwsh-preview-7.5", "busybox1.36", "ruby3.3", "r4", "sh2", "ZSH", "Electron", "bash-", "python.",
    ]

    /// Names that merely contain, start with or end with a listed name, with no digit straight after it.
    private static let reading = [
        "example-node", "nodejs-agent", "shell-agent", "example-agent2", "envoy", "python-example",
        "python-example3", "pythonista", "bashful", "zshrc", "node-gyp", "ssh", "ssh2", "sh-agent", "java-agent",
        "electron-agent", "pwsh-previews", "javascript", "bunny", "example-agent",
    ]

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

    @Test func `the list is exactly the names the registry's list pins`() {
        #expect(KnownShells.names == Set(Self.listed))
        #expect(Self.listed.allSatisfy { $0 == $0.lowercased() })
    }

    @Test(arguments: listed)
    func `every name on the list is recognized`(name: String) {
        #expect(KnownShells.isShellOrInterpreter(path: "/opt/example/bin/\(name)"))
    }

    @Test(arguments: withVersion)
    func `a listed name followed by a version, a digit or anything after one is recognized`(name: String) {
        #expect(KnownShells.isShellOrInterpreter(path: "/opt/example/bin/\(name)"))
    }

    @Test(arguments: reading)
    func `a name that only contains a listed name is not recognized`(name: String) {
        #expect(!KnownShells.isShellOrInterpreter(path: "/opt/example/bin/\(name)"))
    }
}
