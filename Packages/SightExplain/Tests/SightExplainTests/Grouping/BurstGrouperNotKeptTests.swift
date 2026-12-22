// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// How connections whose destination is not kept (`../decisions.md` #98) are grouped: one actor's share a burst, since
/// nothing says whether they went to one place or to several, and the burst says nothing of it either.
struct BurstGrouperNotKeptTests {
    static func bytes(_ sent: UInt64, _ received: UInt64) -> Observed<ByteCounts> {
        .known(ByteCounts(sent: sent, received: received))
    }

    @Test func `one actor's connections with no destination kept are one burst, with their count and bytes`() throws {
        let app = try Subjects.observed("app-a")
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                subject: app, destination: .notKept, bytes: Self.bytes(100, 200), firstSeen: 0, end: 2
            )),
            .connection(Flow.record(
                subject: app, destination: .notKept, bytes: Self.bytes(10, 20), firstSeen: 1, end: 3
            )),
            Marks.watermark(500),
        ])
        #expect(bursts.count == 1, "\(outline(bursts))")
        let burst = try #require(bursts.first)
        #expect(burst.destination == .notKept)
        #expect(burst.connections == 2)
        #expect(burst.bytes == Self.bytes(110, 220))
        #expect(!burst.remote.isKnown)
        #expect(!burst.firstContact.forActor.isKnown)
        #expect(!burst.firstContact.forMac.isKnown)
        #expect(burst.hosts.named.isEmpty && burst.hosts.leftOut == 0)
        #expect(burst.hosts.notNamed == 2)
    }

    @Test func `two actors' connections with no destination kept are two bursts`() throws {
        let first = try Subjects.observed("app-a")
        let second = try Subjects.observed("app-b")
        let bursts = try BurstGrouper.group([
            Flow.ended(first, .notKept, from: 0, to: 2),
            Flow.ended(second, .notKept, from: 1, to: 3),
            Marks.watermark(500),
        ])
        #expect(bursts.map(\.subject.id) == [first.id, second.id], "\(outline(bursts))")
    }

    @Test func `a destination that is not kept is never joined to one that is`() throws {
        let app = try Subjects.observed("app-a")
        let kept = try [
            Places.service("svc-a", host: "api.a.example"),
            Places.host("api.a.example"),
            Places.address(.ipv4(203, 0, 113, 1), .notReported),
            Places.address(.ipv4(203, 0, 113, 1), .notCovered),
            Destination(
                naming: .thisMac(name: nil, port: .unknown(.notReported)),
                claim: nil,
                category: nil,
                ownerKnown: false
            ),
        ]
        for destination in kept {
            let bursts = try BurstGrouper.group([
                Flow.ended(app, destination, from: 0, to: 2),
                Flow.ended(app, .notKept, from: 1, to: 3),
                Marks.watermark(500),
            ])
            #expect(bursts.map(\.destination) == [destination, .notKept], "\(outline(bursts))")
        }
    }

    /// A program that joins the list of browsers while a connection of it is open: the later record moves the
    /// connection to the burst of what is not kept, which holds nothing of where it went.
    @Test func `a connection whose later record is not kept moves, and its new burst names no place`() throws {
        let app = try Subjects.observed("app-a")
        let host = try Places.host("api.a.example")
        let moving = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(moving, subject: app, destination: host, firstSeen: 0)),
            .connection(Flow.record(moving, subject: app, destination: .notKept, firstSeen: 0, lastSeen: 3)),
        ])
        #expect(bursts.map(\.connections) == [0, 1], "\(outline(bursts))")
        let last = try #require(bursts.last)
        #expect(last.destination == .notKept)
        #expect(!last.remote.isKnown)
        #expect(last.hosts.named.isEmpty)
    }
}
