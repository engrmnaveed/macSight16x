// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What a connection's stored facts may and may not say: the tables' CHECKs, held by the initializers.
@Suite("Connection facts")
struct FlowFactsTests {
    @Test func `the times may be equal`() throws {
        let end = try FlowEnd(time: Fixture.time(3), isExact: false, isInsideGap: false)
        let facts = try Fixture.facts(firstSeen: Fixture.time(3), lastSeen: Fixture.time(3), end: end)
        #expect(facts.firstSeen == facts.lastSeen)
        #expect(facts.end == end)
    }

    @Test func `the last sighting is never before the first`() {
        #expect(Fixture.refuses(.lastSeenBeforeFirstSeen) { () throws(FlowValueRefusal) in
            try Fixture.facts(firstSeen: Fixture.time(5), lastSeen: Fixture.time(4.999))
        })
    }

    @Test func `the end is never before the last sighting`() throws {
        let end = try FlowEnd(time: Fixture.time(4), isExact: true, isInsideGap: false)
        #expect(Fixture.refuses(.endBeforeLastSeen) { () throws(FlowValueRefusal) in
            try Fixture.facts(lastSeen: Fixture.time(5), end: end)
        })
    }

    @Test func `an end inside a gap is never exact`() {
        #expect(Fixture.refuses(.exactEndInsideGap) { () throws(FlowValueRefusal) in
            try FlowEnd(time: Fixture.time(9), isExact: true, isInsideGap: true)
        })
    }

    @Test func `an end inside a gap carries bytes not known`() throws {
        let end = try FlowEnd(time: Fixture.time(9), isExact: false, isInsideGap: true)
        #expect(Fixture.refuses(.bytesWithEndInsideGap) { () throws(FlowValueRefusal) in
            try Fixture.facts(bytes: .known(ByteCounts(sent: 0, received: 0)), end: end)
        })
        _ = try Fixture.facts(bytes: .unknown(.notReported), end: end)
        _ = try Fixture.facts(bytes: .unknown(.notCovered), end: end)
        let outside = try FlowEnd(time: Fixture.time(9), isExact: false, isInsideGap: false)
        _ = try Fixture.facts(bytes: .known(ByteCounts(sent: 10, received: 20)), end: outside)
    }

    @Test func `bytes are never past what the store reads back as positive`() throws {
        let largest = UInt64(Int64.max)
        _ = try Fixture.facts(bytes: .known(ByteCounts(sent: largest, received: largest)))
        #expect(Fixture.refuses(.bytesTooLarge) { () throws(FlowValueRefusal) in
            try Fixture.facts(bytes: .known(ByteCounts(sent: largest + 1, received: 0)))
        })
        #expect(Fixture.refuses(.bytesTooLarge) { () throws(FlowValueRefusal) in
            try Fixture.facts(bytes: .known(ByteCounts(sent: 0, received: .max)))
        })
    }

    @Test func `a time that is not a number is refused`() {
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try Fixture.facts(firstSeen: Date(timeIntervalSince1970: .nan))
        })
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try Fixture.facts(lastSeen: Date(timeIntervalSince1970: .infinity))
        })
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowEnd(time: Date(timeIntervalSince1970: .nan), isExact: false, isInsideGap: false)
        })
    }

    @Test func `both ends and the host name are kept together, or none of them`() throws {
        let host = ObservedHostName(name: ObservedString("api.example.com"), source: .flow)
        let notKept = FlowFact<Endpoint>.unknown(.notKept)
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(remote: notKept, local: notKept, hostName: .known(host))
        })
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(remote: notKept, local: notKept, hostName: .unknown(.notCovered))
        })
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(hostName: .unknown(.notKept))
        })
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(remote: .unknown(.notReported), local: notKept, hostName: .unknown(.notKept))
        })
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(remote: notKept, hostName: .unknown(.notKept))
        }, "the local end kept beside a far end that is not")
        #expect(Fixture.refuses(.farEndPartlyKept) { () throws(FlowValueRefusal) in
            try Fixture.facts(local: notKept)
        }, "the local end not kept beside a far end that is")
        let dropped = try Fixture.facts(remote: notKept, local: notKept, hostName: .unknown(.notKept))
        #expect(dropped.destination == .known(.notKept))
    }

    @Test func `a process with a pid below zero is refused`() {
        #expect(Fixture.refuses(.negativeProcessID) { () throws(FlowValueRefusal) in
            try Fixture.facts(process: .known(ProcessKey(pid: -1, startMicroseconds: 1)))
        })
    }

    @Test func `dropping the far end drops both ends and the host, and keeps everything else`() throws {
        let host = ObservedHostName(name: ObservedString("api.example.com"), source: .flow)
        let facts = try Fixture.facts(hostName: .known(host))
        let dropped = facts.farEndNotKept()
        #expect(dropped.remote == .unknown(.notKept))
        #expect(dropped.hostName == .unknown(.notKept))
        #expect(dropped.destination == .known(.notKept))
        #expect(dropped.local == .unknown(.notKept))
        #expect(dropped.direction == facts.direction)
        #expect(dropped.firstSeen == facts.firstSeen)
        #expect(dropped.lastSeen == facts.lastSeen)
        #expect(dropped.sighted == facts.sighted)
        #expect(dropped.connection == facts.connection)
    }

    @Test func `the facts of a provider's record, in store time, with sighted given beside it`() throws {
        let record = ObservedConnection(
            id: Fixture.connectionID(2),
            source: .sampling,
            process: .known(Fixture.processKey),
            transport: .udp,
            local: .known(Fixture.local),
            remote: .known(Fixture.endpoint(Fixture.documentation6, 443)),
            direction: .known(.outbound),
            hostName: .unknown(.notCovered),
            bytes: .unknown(.notCovered),
            firstSeen: Date(timeIntervalSince1970: 100),
            firstSeenIsStart: false,
            lastSeen: Date(timeIntervalSince1970: 105),
            end: ConnectionEnd(time: Date(timeIntervalSince1970: 110), isExact: false)
        )
        let facts = try FlowFacts(record, sighted: false) { $0.addingTimeInterval(1000) }
        #expect(facts.connection == record.id)
        #expect(facts.transport == .known(.udp))
        #expect(facts.remote == .known(Fixture.endpoint(Fixture.documentation6, 443)))
        #expect(facts.firstSeen == Date(timeIntervalSince1970: 1100))
        #expect(facts.lastSeen == Date(timeIntervalSince1970: 1105))
        let end = try FlowEnd(time: Date(timeIntervalSince1970: 1110), isExact: false, isInsideGap: false)
        #expect(facts.end == end)
        #expect(facts.sighted == false)
        #expect(facts.destination == .known(.address(Fixture.documentation6)))
    }

    @Test func `a record a provider gives is held to the same rules`() {
        let record = ObservedConnection(
            id: Fixture.connectionID(3),
            source: .contentFilter,
            process: .known(Fixture.processKey),
            transport: .tcp,
            local: .known(Fixture.local),
            remote: .known(Fixture.endpoint(Fixture.documentation4, 443)),
            direction: .known(.outbound),
            hostName: .unknown(.notReported),
            bytes: .known(ByteCounts(sent: .max, received: 0)),
            firstSeen: Date(timeIntervalSince1970: 100),
            firstSeenIsStart: true,
            lastSeen: Date(timeIntervalSince1970: 100),
            end: nil
        )
        #expect(Fixture.refuses(.bytesTooLarge) { () throws(FlowValueRefusal) in
            try FlowFacts(record, sighted: nil) { $0 }
        })
    }
}
