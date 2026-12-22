// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The ends the pipeline places inside a gap (store.md §15.7).
struct FlowStoreGapEndTests {
    @Test func `only the change that names the gap may place an end inside one`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow()
        flow.end = try FlowEnd(time: Made.time(20), isExact: false, isInsideGap: true)
        #expect(try await fixture.refusal(of: flow.opened(fixture.looks)) == "endInsideGapWithoutGap")
        try await fixture.write(MadeFlow().opened(fixture.looks))
        #expect(try await fixture.refusal(of: flow.updated()) == "endInsideGapWithoutGap")
    }

    @Test func `an end inside a gap is not exact, has no counts, and moves only a last sighting the looks still made`(
    ) async throws {
        // Whether the looks still saw the connection, the latest look the change carries, and what is stored.
        struct Case {
            let sighted: Bool
            let look: Double?
            let lastSeen: Double
        }
        let cases = [
            Case(sighted: true, look: 18, lastSeen: 18), Case(sighted: true, look: nil, lastSeen: 12),
            Case(sighted: true, look: 3, lastSeen: 12), Case(sighted: false, look: 18, lastSeen: 12),
        ]
        for (number, expected) in cases.enumerated() {
            let fixture = try await FlowStoreFixture.make()
            var flow = try MadeFlow(UInt8(number + 1))
            flow.lastSeen = 12
            flow.sighted = expected.sighted
            try await fixture.write(
                flow.opened(fixture.looks),
                flow.endedInsideGap(from: 20, to: 40, lastSeen: expected.look)
            )
            let facts = try await fixture.record(flow).facts
            #expect(facts.lastSeen == Made.time(expected.lastSeen), "case \(number)")
            #expect(try facts.end == FlowEnd(time: Made.time(40), isExact: false, isInsideGap: true))
            #expect(facts.bytes == .unknown(.notCovered))
            #expect(facts.sighted == expected.sighted)
        }
    }

    @Test func `counts that were known are dropped at an end inside a gap, never kept as final`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact()
        try await fixture.write(
            flow.opened(fixture.exact),
            flow.endedInsideGap(from: 20, to: 30, reason: .subscriberFellBehind, bytes: .notReported, lastSeen: 19)
        )
        let facts = try await fixture.record(flow).facts
        #expect(facts.bytes == .unknown(.notReported))
        #expect(facts.lastSeen == Made.time(5), "a provider with exact times makes no looks")
    }

    @Test func `a gap that ends before the last sighting ends the connection at that sighting`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow()
        flow.lastSeen = 50
        try await fixture.write(flow.opened(fixture.looks), flow.endedInsideGap(from: 20, to: 30))
        let facts = try await fixture.record(flow).facts
        #expect(try facts.end == FlowEnd(time: Made.time(50), isExact: false, isInsideGap: true))
    }

    @Test func `why the counts are not known is what the run's coverage gives, or the end is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let looked = try MadeFlow(1)
        let told = try MadeFlow.exact(2)
        try await fixture.write(looked.opened(fixture.looks), told.opened(fixture.exact))
        let wrong = try [
            looked.endedInsideGap(from: 20, to: 30, bytes: .notReported),
            told.endedInsideGap(from: 20, to: 30, bytes: .notCovered),
        ]
        for change in wrong {
            #expect(try await fixture.refusal(of: change) == "bytesReasonOutsideCoverage")
        }
    }

    @Test func `the last sighting an end inside a gap moves goes to the actor, the destination and the contact`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks), flow.endedInsideGap(from: 20, to: 30, lastSeen: 18))
        for table in ["actor", "contact"] {
            #expect(try await fixture.rows("SELECT last_seen FROM \(table)") == [["18.0"]], "\(table)")
        }
        #expect(try await fixture.rows("SELECT last_seen FROM destination WHERE id > 1") == [["18.0"]])
    }
}
