// SPDX-License-Identifier: Apache-2.0

@testable import S6Client
@testable import S6Shared
import Testing

/// The build's values, the report's location, the warm-up, and the client's readings of itself.
struct BuildValuesTests {
    @Test func `the repository carries none of our identifiers: nothing is ours and no report folder is named`() {
        #expect(BuildValues.ownIdentity == nil)
        #expect(BuildValues.clientIdentifier == nil)
        #expect(BuildValues.buildStamp == 0)
        #expect(ReportLocation.folder(clientIdentifier: BuildValues.clientIdentifier) == nil)
    }

    @Test func `the report's folder is named for the client, and only for an identifier of our form`() {
        let folder = ReportLocation.folder(clientIdentifier: Array("example.sight.endpointsecurity".utf8))
        #expect(folder == Array("/Library/Application Support/example.sight.endpointsecurity".utf8))
        if let folder {
            #expect(ReportLocation.report(in: folder) == folder + Array("/s6-report.json".utf8))
            #expect(ReportLocation.temporary(in: folder) == folder + Array("/s6-report.json.partial".utf8))
        }
        for refused in ["", ".hidden", "../etc", "a/b", "a b", "a\u{0}b", "1abc", String(repeating: "a", count: 256)] {
            #expect(ReportLocation.folder(clientIdentifier: Array(refused.utf8)) == nil, "\(refused)")
        }
    }

    @Test func `the warm-up touches every enumeration of the report and every classifier's table`() {
        #expect(Warmup.run() == Warmup.expected)
        #expect(ReportEnumerations.all.count == 19)
    }

    @Test(arguments: [
        ("27.2.1", OSVersionRecord(major: 27, minor: 2, patch: 1)),
        ("27.2", OSVersionRecord(major: 27, minor: 2, patch: 0)),
        ("26", OSVersionRecord(major: 26, minor: 0, patch: 0)),
        ("", OSVersionRecord()),
        ("27.2.1.4", OSVersionRecord()),
        ("27..1", OSVersionRecord()),
        ("27.2.", OSVersionRecord()),
        ("27.x", OSVersionRecord()),
        ("9999999.1", OSVersionRecord()),
    ])
    func `the macOS version is read from its text, or is zero`(text: String, version: OSVersionRecord) {
        #expect(OSVersionText.parse(Array(text.utf8)) == version)
    }

    @Test func `the client's own readings move on`() {
        let clock = SystemClock()
        let first = clock.continuousNanoseconds()
        #expect(clock.continuousNanoseconds() >= first)
        #expect(clock.wallMilliseconds() > 1_700_000_000_000)
        let cost = OwnUsage().sample()
        #expect(cost.userCPUNs > 0)
        #expect(cost.peakResidentBytes > 0)
        #expect(cost.residentBytes == 0)
    }
}
