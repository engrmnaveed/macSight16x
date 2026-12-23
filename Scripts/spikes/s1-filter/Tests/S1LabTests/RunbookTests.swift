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
        let event = HostEvent(kind: .filterStatus, time: ClockReading())
        fields(of: HostReport(events: [event], snapshots: [snapshot]), into: &names)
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

    /// One fault after another. Tests share one pool of threads, one a core, and a case computes to its end: side by
    /// side, these held every thread of a machine with three cores until the last was done, and no other test went on.
    @Test(.serialized, arguments: RunbookFault.shape + RunbookFault.safety)
    func `a fault in the runbook is noticed`(_ fault: RunbookFault) throws {
        let readme = try Self.file("README.md")
        // In the session's own text: an earlier session may hold the same words.
        let start = try #require(readme.range(of: "\n## Session 3 (test Mac)\n"))
        let place = try #require(readme.range(of: fault.old, range: start.upperBound ..< readme.endIndex))
        let broken = readme.replacingCharacters(in: place, with: fault.new)
        let problems = try Self.problems(in: broken)
        #expect(problems.contains { $0.contains(fault.noticed) }, "\(problems)")
    }
}
