// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import Testing

struct FlowGapRecordTests {
    private static func record(from: Date, to: Date) throws(FlowValueRefusal) -> FlowGapRecord {
        try FlowGapRecord(
            source: .sampling,
            stream: .processes,
            from: from,
            to: to,
            reason: .unknown(.notReported)
        )
    }

    @Test func `a gap handed to the store and its record say the same`() throws {
        for reason in GapReason.allCases {
            let gap = try #require(ObservationGap(from: Fixture.time(1), to: Fixture.time(9), reason: reason))
            let record = try FlowGapRecord(FlowGap(source: .contentFilter, stream: .processes, gap: gap))
            #expect(try record == FlowGapRecord(
                source: .contentFilter,
                stream: .processes,
                from: Fixture.time(1),
                to: Fixture.time(9),
                reason: .known(reason)
            ))
        }
    }

    @Test func `a gap keeps its span when its reason is not known`() throws {
        let record = try Self.record(from: Fixture.time(1), to: Fixture.time(1))
        #expect(record.from == Fixture.time(1) && record.to == Fixture.time(1))
        #expect(!record.reason.isKnown)
    }

    @Test func `a gap's times are finite numbers, and it never ends before it starts`() {
        #expect(Fixture.refuses(.gapEndsBeforeItStarts) { () throws(FlowValueRefusal) in
            try Self.record(from: Fixture.time(2), to: Fixture.time(1))
        })
        for time in [Double.infinity, -.infinity, .nan] {
            #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
                try Self.record(from: Fixture.time(1), to: Date(timeIntervalSince1970: time))
            })
        }
    }
}
