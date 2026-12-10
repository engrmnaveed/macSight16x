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
        // A space at the end, which a reviewer reading the file could miss.
        "/opt/example/bin ", "/opt/example/bin  ", "/opt/example ",
        // A space at the start or the end of any folder in it, beside a slash.
        "/opt/example /bin", "/opt/ example/bin", "/ opt/example/bin", "/opt /example", "/opt/ /bin",
        "/Applications/Example Agent.app /Contents/MacOS", "/Applications/ Example Agent.app/Contents/MacOS",
    ])
    func `a folder that is not plain, absolute and printable ASCII is refused`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == .badPath)
    }

    @Test(arguments: [
        "", "bin/example-agent", ".", "..", "example\nagent", "exämple",
        // A space at either end, which a reviewer reading the file could miss.
        "example-agent ", " example-agent", " ", "  ", "example-agent  ",
    ])
    func `a file name that is empty, has a slash, is a dot or is not printable ASCII is refused`(_ name: String) {
        #expect(File.refusal(Self.file("/opt/example/bin", name)) == .badPath)
    }

    @Test func `spaces inside a folder or a file name read`() {
        let file = Self.file("/Applications/Example Agent.app/Contents/MacOS", "Example Agent")

        #expect(File.refusal(file) == nil)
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
        // Where the automounter puts home folders and network volumes, and the volume-by-number folder.
        "/home", "/home/example/bin", "/Network", "/Network/Servers/example", "/net", "/net/example/bin", "/.vol",
        "/.vol/1/2",
        // Letter case does not matter on the Mac's usual volume.
        "/TMP/example", "/Tmp", "/Private/Var/example", "/VAR/db", "/Etc", "/DEV", "/Cores", "/VOLUMES/Example",
        "/users/shared", "/USERS/example", "/uSeRs", "/HOME/example", "/network/example", "/NET", "/.VOL/1",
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
        "/homebrew/bin", "/opt/homebrew/bin", "/Networks/example", "/network2", "/netx/bin", "/opt/net/example",
        "/.volume/example", "/vol/example", "/opt/.vol/example",
    ])
    func `a folder macOS does not own and that is not shared reads`(_ directory: String) {
        #expect(File.refusal(Self.file(directory)) == nil)
    }
}

@Suite("Model hosts in a registry file")
struct RegistryModelHostTests {
    @Test(arguments: [
        "API.agent.example", "*.agent.example", "agent", "agent.example.", ".agent.example", "127.0.0.1",
        "api.agent.example:443", "-api.agent.example", "api-.agent.example", "api_x.agent.example",
        "\u{0430}pi.agent.example", "api..agent.example", "", "https://api.agent.example",
        String(repeating: "a", count: 64) + ".example",
        // A last label that starts with a digit: URL parsers read some of these as the last part of an address.
        "api.0x7f", "1.2.3.0x4", "api.agent.0x", "api.agent.0xff", "api.agent.1", "agent.1abc", "a.9", "127.0.0.01",
        "agent.example.0x7f000001", "agent.0x7f.1", "agent.4294967295",
    ])
    func `a model host that is not a plain lower-case host name is refused`(_ host: String) {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [.string(host)])])) == .badHost)
    }

    @Test(arguments: [
        "api.agent.example",
        "a.b",
        "eu-1.api.agent.example",
        String(repeating: "a", count: 63) + ".example",
        // A label that starts with a digit is fine anywhere but last, and a last label may end in a digit.
        "1.agent.example", "0x7f.agent.example", "127.0.agent.example", "api.agent.x1", "a.b1", "agent.xn--p1ai",
    ])
    func `a plain lower-case host name reads`(_ host: String) {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [.string(host)])])) == nil)
    }

    @Test func `a model host that is not text is refused`() {
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: [7])])) == .wrongType)
        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: "api.agent.example")])) == .wrongType)
    }
}
