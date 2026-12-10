// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ProbeKit
import Testing

struct CommandTests {
    private struct Result {
        var status: Int32
        var output: String
        var errors: String
    }

    private func run(_ arguments: [String], in system: InventedSystem = Machine.system) -> Result {
        var output = ""
        var errors = ""
        let status = Command.run(
            arguments: arguments,
            source: system,
            output: { output += $0 },
            errors: { errors += $0 }
        )
        return Result(status: status, output: output, errors: errors)
    }

    @Test func `help prints the usage and succeeds`() {
        let result = run(["--help"])
        #expect(result.status == Command.succeeded)
        #expect(result.output == Command.usage + "\n")
        #expect(result.errors.isEmpty)
    }

    @Test func `the usage says what is never read and that it never lists every process`() {
        #expect(Command.usage.contains("never reads a process's arguments, environment or working directory"))
        #expect(Command.usage.contains("other processes on the Mac"))
        #expect(Command.usage.contains("anchor apple generic"))
    }

    @Test func `a command line that cannot be used prints nothing to the output and a reason to the errors`() {
        for arguments in [[], ["nonsense"], ["--ancestors"], ["1"], ["--bogus", "7"]] {
            let result = run(arguments)
            #expect(result.status == Command.badUsage)
            #expect(result.output.isEmpty)
            #expect(result.errors.hasPrefix("probe: "))
            #expect(result.errors.contains("Usage: probe"))
        }
    }

    @Test func `pointing at one process prints text and succeeds`() {
        let result = run([String(Machine.agent)])
        #expect(result.status == Command.succeeded)
        #expect(result.output.hasPrefix("probe output, format 1\n"))
        #expect(result.output.contains("[1] pointed at, parent not listed\n"))
        #expect(result.output.contains("4 processes listed."))
        #expect(result.errors.isEmpty)
    }

    @Test func `the flag for json prints one json document`() throws {
        let result = run(["--json", String(Machine.agent)])
        #expect(result.status == Command.succeeded)
        let document = try JSONSerialization.jsonObject(with: Data(result.output.utf8))
        let object = try #require(document as? [String: Any])
        #expect((object["processes"] as? [Any])?.count == 4)
        #expect(object["format"] as? Int == JSONRenderer.format)
    }

    @Test func `the ancestors flag adds the chain above`() {
        let result = run(["--ancestors", String(Machine.agent)])
        #expect(result.output.contains("[1] ancestor, parent not listed\n"))
        #expect(result.output.contains("[4] pointed at, parent [3]\n"))
        #expect(result.output.contains("7 processes listed."))
    }

    @Test func `no process id reaches the output, in text or in json`() {
        let ids = [Machine.terminal, Machine.shell, Machine.agent, Machine.node, Machine.fetch, Machine.git]
        for flags in [[], ["--json"], ["--ancestors"], ["--ancestors", "--json"]] {
            let result = run(flags + [String(Machine.agent)])
            for pid in ids {
                #expect(!result.output.contains(String(pid)), "\(flags) shows \(pid)")
            }
            #expect(!result.output.contains("7010"))
        }
    }

    @Test func `the home folder does not reach the output`() {
        for flags in [[], ["--json"]] {
            let result = run(flags + ["--ancestors", String(Machine.agent)])
            #expect(result.output.contains("~/.example/bin/example-agent"))
            #expect(!result.output.contains("/Users/example"))
        }
    }

    @Test func `a process that cannot be found is reported, and the others still are`() {
        let result = run(["99999", String(Machine.node)])
        #expect(result.status == Command.someNotFound)
        let unread = "[1] pointed at, parent not listed\n    path:" + String(repeating: " ", count: 17)
        #expect(result.output.contains(unread + "not read (no such process)\n"))
        #expect(result.output.contains("/opt/example/bin/node"))
        #expect(result.errors == "probe: 1 of the processes you named could not be found\n")
        #expect(!result.errors.contains("99999"))
    }

    @Test func `launchd is refused as a starting point`() {
        let result = run(["1", String(Machine.agent)])
        #expect(result.status == Command.badUsage)
        #expect(result.output.isEmpty)
    }

    @Test func `hostile text in a path or an identifier does not reach the output raw`() {
        var system = Machine.system
        let forged = "\nsigning identifier:    com.apple.x"
        system.processes[Machine.agent]?.path = "/Users/example/\u{1B}[31m\u{202E}evil" + forged
        system.processes[Machine.agent]?.signing = .team("com.example.\u{9B}x\u{85}y", team: "TEAM\u{200B}1\r")
        for flags in [[], ["--json"]] {
            let result = run(flags + [String(Machine.agent)])
            let raw = result.output.unicodeScalars.filter { $0 != "\n" && Escaping.needsEscape($0) }
            #expect(raw.isEmpty, "\(flags): \(raw.count) raw characters")
            #expect(!result.output.split(separator: "\n").contains { $0.hasPrefix("signing identifier") })
        }
    }

    @Test func `the same text and the same json come every time`() {
        let first = run(["--ancestors", String(Machine.shell)])
        let firstJSON = run(["--json", "--ancestors", String(Machine.shell)])
        for _ in 0 ..< 10 {
            #expect(run(["--ancestors", String(Machine.shell)]).output == first.output)
            #expect(run(["--json", "--ancestors", String(Machine.shell)]).output == firstJSON.output)
        }
    }
}
