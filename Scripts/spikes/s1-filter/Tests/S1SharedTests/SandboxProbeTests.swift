// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared
import Testing

/// The write probe, in a temporary folder of the test's own.
struct SandboxProbeTests {
    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "s1-probe-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func `the first start writes, reads back and deletes, and keeps one file`() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = SandboxProbe.run(.temporary, directory: folder.appending(path: "probe"))
        #expect(first.available)
        #expect(first.directoryErrno == 0)
        #expect(first.writeErrno == 0)
        #expect(first.readMatched)
        #expect(first.deleteErrno == 0)
        #expect(!first.keptFoundAtStart)
        #expect(first.keptWriteErrno == 0)
        let transient = folder.appending(path: "probe").appending(path: SandboxProbe.transientName)
        #expect(!FileManager.default.fileExists(atPath: transient.path(percentEncoded: false)))

        let second = SandboxProbe.run(.temporary, directory: folder.appending(path: "probe"))
        #expect(second.keptFoundAtStart)
        #expect(second.keptIntactAtStart)
    }

    @Test func `a link in the place of a probe file is followed neither to write nor to read`() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let directory = folder.appending(path: "probe")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let outsideToWrite = folder.appending(path: "outside-to-write")
        let outsideToRead = folder.appending(path: "outside-to-read")
        try Data("untouched".utf8).write(to: outsideToWrite)
        // What the kept file must hold to be accepted, so that only the link can keep it from being read.
        try Data(SandboxProbe.content).write(to: outsideToRead)
        try FileManager.default.createSymbolicLink(
            at: directory.appending(path: SandboxProbe.transientName), withDestinationURL: outsideToWrite
        )
        try FileManager.default.createSymbolicLink(
            at: directory.appending(path: SandboxProbe.keptName), withDestinationURL: outsideToRead
        )
        let result = SandboxProbe.run(.temporary, directory: directory)
        #expect(result.writeErrno == ELOOP)
        #expect(try Data(contentsOf: outsideToWrite) == Data("untouched".utf8))
        #expect(!result.keptFoundAtStart)
        #expect(!result.keptIntactAtStart)
        #expect(result.keptWriteErrno == ELOOP)
        #expect(try Data(contentsOf: outsideToRead) == Data(SandboxProbe.content))
    }

    @Test func `a location the system names no directory for is reported as unavailable`() {
        let result = SandboxProbe.run(.appGroup, directory: nil, teamPrefix: "EXAMPLETM1.")
        #expect(!result.available)
        #expect(!result.pathHasTeamPrefix)
    }

    @Test func `a location that cannot be written reports the error number`() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "a-file")
        try Data([1]).write(to: file)
        let result = SandboxProbe.run(.systemSupport, directory: file.appending(path: "below"))
        #expect(result.directoryErrno == ENOTDIR)
        #expect(result.writeErrno == ENOTDIR)
        #expect(!result.readMatched)
    }

    @Test func `the app group's path is checked for the team's prefix and not reported`() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let group = folder.appending(path: "EXAMPLETM1.com.example.app")
        let result = SandboxProbe.run(.appGroup, directory: group, teamPrefix: "EXAMPLETM1.")
        #expect(result.pathHasTeamPrefix)
        let other = SandboxProbe.run(.temporary, directory: group, teamPrefix: "EXAMPLETM1.")
        #expect(!other.pathHasTeamPrefix)
    }
}

/// The small fixed types.
struct FixedValueTests {
    @Test(arguments: [
        ("20261211.101530", BuildStamp?.some(BuildStamp(date: 20_261_211, time: 101_530))),
        ("1", nil), ("2026121.101530", nil), ("20261211.10153a", nil), ("20261211.101530.1", nil), ("", nil),
    ] as [(String, BuildStamp?)])
    func `a build stamp is read only from its exact form`(text: String, expected: BuildStamp?) {
        #expect(BuildStamp.parse(text) == expected)
    }

    @Test func `a scenario is found only by its fixed name`() {
        for scenario in Scenario.allCases {
            #expect(Scenario.named(scenario.rawValue) == scenario)
        }
        #expect(Scenario.named("Safari") == nil)
        #expect(Scenario.named("safari ") == nil)
    }
}
