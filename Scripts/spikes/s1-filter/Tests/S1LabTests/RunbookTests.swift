// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Lab
@testable import S1Shared
import Testing

/// Session 3 of the runbook keeps the shape it was agreed on, and names only what is there: read from README.md, and
/// read again with one fault put in at a time, each of which must be noticed.
struct RunbookTests {
    private static let spike = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func file(_ name: String) throws -> String {
        try String(contentsOf: spike.appending(path: name), encoding: .utf8)
    }

    /// The names of every field in a value and in the records inside it.
    private static func fields(of value: Any, into names: inout Set<String>) {
        for child in Mirror(reflecting: value).children {
            if let name = child.label {
                names.insert(name)
            }
            fields(of: child.value, into: &names)
        }
    }

    /// Every fixed name a report, the host or the lab can show.
    private static var known: Set<String> {
        var snapshot = FilterSnapshot()
        snapshot.labFlows = [LabRow.blank.report]
        snapshot.chromePrograms.named = [ProgramCount(name: ObservedName("name".utf8), nameCut: false)]
        var names = LabReportTests.caseNames
        fields(of: HostReport(snapshots: [snapshot]), into: &names)
        fields(of: LabReportTests.full, into: &names)
        names.formUnion(DataMode.allCases.map(\.rawValue))
        names.formUnion(DataScope.allCases.map(\.rawValue))
        names.formUnion(Scenario.allCases.map(\.rawValue))
        names.formUnion(HostEventKind.allCases.map(\.rawValue))
        return names
    }

    private static func problems(in readme: String) throws -> [String] {
        let runbook = try #require(Runbook(readme: readme), "session 3 was not found")
        return try runbook.problems(known: known, build: file("build"))
    }

    @Test func `session 3 keeps its shape`() throws {
        let problems = try Self.problems(in: Self.file("README.md"))
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    struct Fault: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var old: String
        var new: String
        var noticed: String
    }

    static let faults = [
        Fault(
            testDescription: "an agent's step with a password", old: "1. **Mode off**, **Save report**, **Disable",
            new: "1. `sudo true`, **Save report**, **Disable", noticed: "sudo stands outside"
        ),
        Fault(
            testDescription: "an agent's step in System Settings", old: "**The agent**, last, whatever",
            new: "**The agent**, last, in System Settings → Network, whatever",
            noticed: "System Settings → stands outside"
        ),
        Fault(
            testDescription: "a command of the agent's that nobody listed", old: "(`fdesetup status` only reads)",
            new: "(`fdesetup disable`)", noticed: "not on the list of what the agent runs"
        ),
        Fault(
            testDescription: "a step of the owner's with no paragraph", old: "**Yours:** stop the filter for 20",
            new: "Stop the filter for 20", noticed: "3.7: its title and its **Yours:** part"
        ),
        Fault(
            testDescription: "a paragraph with no reason", old: "Why yours: the login is your password, and",
            new: "The login is your password, and", noticed: "does not say why"
        ),
        Fault(
            testDescription: "a paragraph with nothing that waits", old: "Waiting on it: the end of the session.",
            new: "", noticed: "does not say why"
        ),
        Fault(
            testDescription: "a bare command", old: "**Yours:** stop the filter for 20 seconds with one line, which",
            new: "**Yours:** `sudo sh`, which", noticed: "does not start with what it is"
        ),
        Fault(
            testDescription: "a title that names nobody", old: "(yours, with the agent)\n\n**The agent**, before it",
            new: "\n\n**The agent**, before it", noticed: "3.7 does not say who"
        ),
        Fault(
            testDescription: "a step left out", old: "### 3.5 Safari and Chrome", new: "### Safari and Chrome",
            noticed: "the steps are not"
        ),
        Fault(
            testDescription: "a way to a step that is not there", old: "go to 3.9 |\n| not `200`",
            new: "go to 3.12 |\n| not `200`", noticed: "3.12 is named"
        ),
        Fault(
            testDescription: "minutes that do not add up", old: "still shows the filter) | 6 |",
            new: "still shows the filter) | 16 |", noticed: "minutes do not come"
        ),
        Fault(
            testDescription: "a step of the owner's that the table forgets", old: "| 3.7 | Stop the filter",
            new: "| | Stop the filter", noticed: "is not the list of them"
        ),
        Fault(
            testDescription: "a command the lab does not take", old: "$LAB nq --runs 5 > $OUT/lab-nq-statisticsLow",
            new: "$LAB nq --run 5 > $OUT/lab-nq-statisticsLow", noticed: "the lab does not take: nq --run 5"
        ),
        Fault(
            testDescription: "a run that is too long", old: "$LAB hold --seconds 300",
            new: "$LAB hold --seconds 400", noticed: "the lab does not take: hold --seconds 400"
        ),
        Fault(
            testDescription: "two runs with one report", old: "$OUT/lab-crash2-hold-remote.json",
            new: "$OUT/lab-crash1-hold-remote.json", noticed: "no report of its own"
        ),
        Fault(
            testDescription: "two runs on one port", old: "$LAB hold --remote --seconds 90 > $OUT/lab-crash1",
            new: "$LAB hold --seconds 90 > $OUT/lab-crash1", noticed: "the lab's port run together"
        ),
        Fault(
            testDescription: "a mode that is not there", old: "| 3.3c | `statisticsMedium` |",
            new: "| 3.3c | `statisticsMiddle` |", noticed: "no such name: statisticsMiddle"
        ),
        Fault(
            testDescription: "an event that is not there", old: "`filterDisableSaved`", new: "`filterDisabledSaved`",
            noticed: "no such name: filterDisabledSaved"
        ),
        Fault(
            testDescription: "a key no report has", old: "'.extensionPID'", new: "'.extensionPid'",
            noticed: "no such key: extensionPid"
        ),
        Fault(
            testDescription: "an answer the build does not give", old: "\"The host's signature verifies\"",
            new: "\"The host's signature is right\"", noticed: "the build has no answer"
        ),
    ]

    @Test(arguments: faults)
    func `a fault in the runbook is noticed`(_ fault: Fault) throws {
        let readme = try Self.file("README.md")
        // In the session's own text: an earlier session may hold the same words.
        let start = try #require(readme.range(of: "\n## Session 3 (test Mac)\n"))
        let place = try #require(readme.range(of: fault.old, range: start.upperBound ..< readme.endIndex))
        let broken = readme.replacingCharacters(in: place, with: fault.new)
        let problems = try Self.problems(in: broken)
        #expect(problems.contains { $0.contains(fault.noticed) }, "\(problems)")
    }
}
