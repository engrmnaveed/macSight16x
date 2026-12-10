// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct OptionsTests {
    @Test func `process ids and flags are read in any order`() {
        let parsed = Options.parse(["--json", "4242", "--ancestors", "17"])
        #expect(parsed == .run(Options(pointedAt: [4242, 17], includesAncestors: true, json: true)))
    }

    @Test func `no flags means text, no ancestors`() {
        #expect(Options.parse(["4242"]) == .run(Options(pointedAt: [4242])))
    }

    @Test func `an id given twice counts once`() {
        #expect(Options.parse(["4242", "7", "4242"]) == .run(Options(pointedAt: [4242, 7])))
    }

    @Test func `help wins wherever it is`() {
        #expect(Options.parse(["--help"]) == .help)
        #expect(Options.parse(["4242", "-h"]) == .help)
    }

    @Test func `no process id is a usage error`() {
        #expect(Options.parse([]) == .invalid("name at least one process id"))
        #expect(Options.parse(["--json", "--ancestors"]) == .invalid("name at least one process id"))
    }

    private static let notIDs = ["abc", "4x", "1e3", "+5", "-5", "4 2", "4.2", "٣", "", " 7", "0x10", "99999999999"]

    @Test(arguments: notIDs.filter { !$0.hasPrefix("-") })
    func `anything but plain digits that fit a process id is refused`(argument: String) {
        guard case let .invalid(message) = Options.parse([argument]) else {
            Issue.record("accepted \(argument)")
            return
        }
        #expect(message.hasSuffix("is not a process id"))
    }

    @Test(arguments: ["-5", "-x", "--all", "--ancestor", "-"])
    func `an unknown option is refused`(argument: String) {
        guard case let .invalid(message) = Options.parse([argument, "4242"]) else {
            Issue.record("accepted \(argument)")
            return
        }
        #expect(message.hasPrefix("unknown option"))
    }

    @Test(arguments: ["0", "1", "00", "01"])
    func `the kernel and launchd are refused, since pointing at them would list every process`(argument: String) {
        guard case let .invalid(message) = Options.parse([argument]) else {
            Issue.record("accepted \(argument)")
            return
        }
        #expect(message.contains("would list every process"))
    }

    @Test func `the largest process id that fits is accepted`() {
        #expect(Options.parse([String(Int32.max)]) == .run(Options(pointedAt: [Int32.max])))
    }

    @Test func `too many process ids are refused`() {
        let many = (0 ..< (Limits.pointedAtProcesses + 1)).map { String(1000 + $0) }
        #expect(Options.parse(many) == .invalid("name at most \(Limits.pointedAtProcesses) process ids"))
        let allowed = (0 ..< Limits.pointedAtProcesses).map { String(1000 + $0) }
        #expect(Options.parse(allowed) != .invalid("name at most \(Limits.pointedAtProcesses) process ids"))
    }

    @Test func `an argument echoed in a message is cut short and escaped`() {
        let hostile = "\u{1B}[2J" + String(repeating: "x", count: 100)
        guard case let .invalid(message) = Options.parse([hostile]) else {
            Issue.record("accepted a hostile argument")
            return
        }
        #expect(!message.contains("\u{1B}"))
        #expect(message.contains("\\u{1B}[2J"))
        #expect(message.contains("..."))
        #expect(message.count < 120)
    }
}
