// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The grouper counts, for each burst, the connections not known to be outbound (the lead's ruling R3 on M2-10), so
/// that no line says the subject reached out unless every connection in it was seen to be opened on this Mac.
struct BurstGrouperDirectionTests {
    static func flowing(_ bursts: [Burst]) throws -> Burst {
        try #require(bursts.first { $0.line == .flowing && $0.connections > 0 })
    }

    @Test func `inbound, not known and inferred connections are counted, and an outbound one seen as such is not`(
    ) throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("registry")
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(subject: app, destination: place, firstSeen: 0, end: 1)),
            .connection(Flow.record(
                subject: app,
                destination: place,
                firstSeen: 1,
                end: 2,
                direction: .known(.inbound)
            )),
            .connection(Flow.record(
                subject: app, destination: place, firstSeen: 2, end: 3, direction: .unknown(.notReported)
            )),
            .connection(Flow.record(subject: app, destination: place, firstSeen: 3, end: 4, directionInferred: true)),
        ])
        let burst = try Self.flowing(bursts)
        #expect(burst.connections == 4)
        #expect(burst.notKnownOutbound == 3)
    }

    @Test func `a connection is not known outbound once any of its records said otherwise`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("registry")
        let outThenIn = ConnectionID()
        let inThenOut = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(outThenIn, subject: app, destination: place, firstSeen: 0)),
            .connection(Flow.record(
                inThenOut,
                subject: app,
                destination: place,
                firstSeen: 0,
                direction: .known(.inbound)
            )),
            .connection(Flow.record(
                outThenIn, subject: app, destination: place, firstSeen: 0, end: 5, direction: .known(.inbound)
            )),
            .connection(Flow.record(inThenOut, subject: app, destination: place, firstSeen: 0, end: 5)),
        ])
        let burst = try Self.flowing(bursts)
        #expect(burst.connections == 2)
        #expect(burst.notKnownOutbound == 2)
    }

    @Test func `a connection that moves keeps what its records said of its direction`() throws {
        let app = try Subjects.observed("app-a")
        let address = try Places.address(.ipv4(203, 0, 113, 5))
        let named = try Places.host("files.drop.example")
        let held = ConnectionID()
        let renamed = ConnectionID()
        let hold = HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(held, subject: app, destination: named, firstSeen: 0, direction: .known(.inbound))),
            .connection(Flow.record(
                held, subject: app, destination: named, firstSeen: 0, lastSeen: 5, verdict: .hold, reason: .scored,
                hold: hold
            )),
            .connection(Flow.record(
                renamed, subject: app, destination: address, firstSeen: 0, direction: .unknown(.notReported)
            )),
            .connection(Flow.record(renamed, subject: app, destination: named, firstSeen: 0, lastSeen: 5)),
        ])
        let line = try #require(bursts.first { $0.line != .flowing })
        #expect(line.connections == 1)
        #expect(line.notKnownOutbound == 1)
        let host = try #require(bursts.first { $0.line == .flowing && $0.destination == named && $0.connections > 0 })
        #expect(host.notKnownOutbound == 1)
        // The bursts they left count them no more.
        #expect(bursts.filter { $0.connections == 0 }.allSatisfy { $0.notKnownOutbound == 0 })
    }
}
