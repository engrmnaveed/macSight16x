// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The XPC protocol's version: the filter answers calls of its own version alone.
struct ControlProtocolTests {
    @Test func `the protocol is at version 2, and a call of version 1, or of any other, is refused`() {
        #expect(ControlProtocol.version == 2)
        #expect(ControlProtocol.accepts(2))
        for version in [1, 0, -1, -2, 3, 20, Int.min, Int.max] {
            #expect(!ControlProtocol.accepts(version), "version \(version)")
        }
    }

    @Test func `a host's events of the data modes are fixed names`() {
        for kind in [HostEventKind.modeSet, .modeSetFailed, .loopbackRulesSet, .loopbackRulesFailed] {
            #expect(HostEventKind.allCases.contains(kind))
            #expect(ReportSchemaTests.caseNames.contains(kind.rawValue))
        }
    }
}
