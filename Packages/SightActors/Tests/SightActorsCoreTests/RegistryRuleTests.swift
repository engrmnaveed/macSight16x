// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

@Suite("Path rules in a registry file")
struct RegistryPathRuleTests {
    static func file(_ directory: String, _ name: String = "example-agent") -> JSONValue {
        File.file(agents: [File.entry(match: [File.path(directory: .string(directory), name: .string(name))])])
    }

    @Test(arguments: [
        "opt/example/bin", "~/bin", "/", "/opt/example/bin/", "/opt//bin", "/opt/./bin", "/opt/../bin", "/..",
        "/opt/example/bin\t", "/opt/ex\u{0}ample", "/opt/exämple/bin", "/opt/example/bin\u{7F}",
    ])
    func `a folder that is not plain, absolute and printable ASCII is refused`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == .badPath)
    }

    @Test(arguments: ["", "bin/example-agent", ".", "..", "example\nagent", "exämple"])
    func `a file name that is empty, has a slash, is a dot or is not printable ASCII is refused`(_ name: String) {
        #expect(File.refusal(Self.file("/opt/example/bin", name)) == .badPath)
    }

    @Test(arguments: [
        "/usr/bin", "/usr", "/usr/libexec", "/usr/lib/example", "/System/Library/Frameworks", "/system/library",
        "/SYSTEM/Applications", "/bin", "/sbin", "/Library/Apple/usr/bin", "/library/apple", "/USR/BIN",
        "/usr/localbin",
    ])
    func `a folder macOS owns is refused, in any letter case`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == .systemFolder)
    }

    /// Folders that every account, or any mounted disk, can write to, that hold system data or that belong to a
    /// person. A path rule there would be met by whatever writes a file to it, and every home folder would put an
    /// account name in a public file.
    static let sharedFolders = [
        "/tmp", "/tmp/example", "/private", "/private/tmp/example", "/private/var/folders/xx/example",
        "/private/var/db", "/private/etc", "/private/example", "/var", "/var/tmp/example", "/var/db/example", "/etc",
        "/etc/example", "/dev", "/dev/example", "/cores", "/cores/example", "/Volumes", "/Volumes/Example/bin",
        "/Users", "/Users/Shared/example/bin", "/Users/example/bin",
        "/Users/example/Library/Application Support/Example",
        // Letter case does not matter on the Mac's usual volume.
        "/TMP/example", "/Tmp", "/Private/Var/example", "/VAR/db", "/Etc", "/DEV", "/Cores", "/VOLUMES/Example",
        "/users/shared", "/USERS/example", "/uSeRs",
    ]

    @Test(arguments: sharedFolders)
    func `a folder that every account or any disk can write to, or a person's own, is refused`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == .sharedFolder)
    }

    @Test(arguments: [
        "/usr/local/bin", "/USR/Local/bin", "/usr/local", "/opt/example/bin", "/opt/example/tools",
        "/Library/Application Support/Example/bin", "/Applications/Example Agent.app/Contents/MacOS", "/usrx/bin",
        "/binaries", "/Library/Example",
        // Only the first component is a shared folder: these names merely contain or start with one.
        "/tmpfiles/bin", "/variable/bin", "/etcetera", "/devices", "/coresight", "/VolumesX/example", "/Usersx/bin",
        "/Users2/bin", "/opt/tmp/example", "/opt/var/example", "/opt/Users/example", "/Library/Users/example",
    ])
    func `a folder macOS does not own and that is not shared reads`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == nil)
    }

    @Test(arguments: [
        "node", "python3", "python3.12", "Python3", "bash", "bash-5.2", "sh", "zsh", "ZSH", "env", "osascript", "ruby",
        "perl5.34", "deno", "bun", "lua5.4", "npx", "pwsh", "fish", "node-22",
    ])
    func `a rule naming a shell, an interpreter or a launcher is refused`(_ name: String) {
        #expect(File.refusal(Self.file("/opt/example/bin", name)) == .interpreter)
    }

    /// The names `Scripts/probe` reports as a shell or interpreter (`KnownShells.names`), copied here because the
    /// probe is a package of its own. A program the probe flags can never be named by a path rule.
    static let probeShells = [
        "sh", "bash", "zsh", "fish", "dash", "ksh", "csh", "tcsh", "ash", "nu", "nushell", "elvish", "xonsh", "pwsh",
        "powershell", "node", "nodejs", "bun", "deno", "tsx", "python", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "java", "osascript", "tclsh", "rscript", "julia", "dotnet",
    ]

    @Test(arguments: probeShells)
    func `every name the probe reports as a shell or interpreter is refused`(_ name: String) {
        #expect(File.refusal(Self.file("/opt/example/bin", name)) == .interpreter)
    }

    @Test(arguments: ["example-node", "nodejs-agent", "shell-agent", "example-agent2", "envoy", "python-example"])
    func `a name that only contains an interpreter's name reads`(_ name: String) {
        #expect(File.refusal(Self.file("/opt/example/bin", name)) == nil)
    }
}

@Suite("Model hosts in a registry file")
struct RegistryModelHostTests {
    @Test(arguments: [
        "API.agent.example", "*.agent.example", "agent", "agent.example.", ".agent.example", "127.0.0.1",
        "api.agent.example:443", "-api.agent.example", "api-.agent.example", "api_x.agent.example",
        "\u{0430}pi.agent.example", "api..agent.example", "", "https://api.agent.example",
        String(repeating: "a", count: 64) + ".example",
    ])
    func `a model host that is not a plain lower-case host name is refused`(_ host: String) {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [.string(host)])])) == .badHost)
    }

    @Test(arguments: [
        "api.agent.example",
        "a.b",
        "eu-1.api.agent.example",
        String(repeating: "a", count: 63) + ".example"
    ])
    func `a plain lower-case host name reads`(_ host: String) {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [.string(host)])])) == nil)
    }

    @Test func `a model host that is not text is refused`() {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [7])])) == .wrongType)
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: "api.agent.example")])) == .wrongType)
    }
}
