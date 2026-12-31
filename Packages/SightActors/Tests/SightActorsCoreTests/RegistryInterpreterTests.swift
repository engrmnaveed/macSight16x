// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import Testing

/// The cases that decide whether a file name is a shell, an interpreter or a launcher.
///
/// `Scripts/probe` is a package of its own and keeps its own list (`KnownShells`), so these tables are written out
/// again in `KnownShellsTests`, the same cases in the same words. A name added to one list is added to the other
/// and to both tables, or one of the two tests fails.
enum InterpreterCases {
    /// Every name on the list, in lower case. The list is not complete and cannot be: it names what is known.
    static let listed = [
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

    /// Names that are a listed name and then a digit and anything after it, or a version, in any letter case. The
    /// free-threaded and the universal builds of CPython are named like this, and so is a pre-release of LuaJIT.
    static let withVersion = [
        "python3", "Python3", "python3.12", "python3.13t", "python3t", "python3-intel64", "python3.12-intel64",
        "PYTHON3.13T", "python3x", "bash-5.2", "node-22", "perl5.34", "lua5.4", "luajit-2.1.0-beta3", "pwsh-preview7",
        "pwsh-preview-7.5", "busybox1.36", "ruby3.3", "r4", "sh2", "ZSH", "Electron", "bash-", "python.",
    ]

    /// Names that merely contain, start with or end with a listed name, with no digit straight after it.
    static let reading = [
        "example-node", "nodejs-agent", "shell-agent", "example-agent2", "envoy", "python-example",
        "python-example3", "pythonista", "bashful", "zshrc", "node-gyp", "ssh", "ssh2", "sh-agent", "java-agent",
        "electron-agent", "pwsh-previews", "javascript", "bunny", "example-agent",
    ]
}

@Suite("Shells, interpreters and launchers in registry rules")
struct RegistryInterpreterTests {
    static func refusal(_ name: String) -> RegistryRefusal? {
        File.refusal(RegistryPathRuleTests.file("/opt/example/bin", name))
    }

    @Test func `the list is exactly the names the tables pin, and the probe pins the same`() {
        #expect(RegistryText.interpreters == Set(InterpreterCases.listed.map { Array($0.utf8) }))
        #expect(InterpreterCases.listed.allSatisfy { $0 == $0.lowercased() })
    }

    @Test(arguments: InterpreterCases.listed)
    func `every name on the list is refused`(_ name: String) {
        #expect(Self.refusal(name) == .interpreter)
    }

    @Test(arguments: InterpreterCases.withVersion)
    func `a listed name followed by a version, a digit or anything after one is refused`(_ name: String) {
        #expect(Self.refusal(name) == .interpreter)
    }

    @Test(arguments: InterpreterCases.reading)
    func `a name that only contains a listed name reads`(_ name: String) {
        #expect(Self.refusal(name) == nil)
    }

    @Test func `a signature cannot claim a listed runner by its identifier or its last part`() {
        func refusal(_ identifier: String) -> RegistryRefusal? {
            File.refusal(File.file(agents: [File.entry(match: [File.signature(id: .string(identifier))])]))
        }
        for name in InterpreterCases.listed + InterpreterCases.withVersion {
            #expect(refusal(name) == .interpreter, "\(name)")
        }
        #expect(refusal("com.example.Node") == .interpreter)
        #expect(refusal("com.example.python3") == .interpreter)
        #expect(refusal("com.example.node-gyp") == nil)
        #expect(refusal("com.electron.example") == nil)
    }
}
