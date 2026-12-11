// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A first contact survives a move that changes only the line (the lead's follow-up on merging M2-10's grouping): a
/// flowing connection that is held keeps its "new", whatever its later records say of it. A move to another
/// destination or another subject takes the record's flags, since the earlier ones were about another destination or
/// another actor.
struct BurstGrouperFirstContactTests {
    static let first = try? ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
    static let notFirst = try? ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false))

    static func contacts() throws
        -> (first: ConnectionActivity.FirstContact, notFirst: ConnectionActivity.FirstContact)
    {
        try (#require(first), #require(notFirst))
    }

    static func held(_ bursts: [Burst]) throws -> Burst {
        try #require(bursts.first {
            if case .held = $0.line {
                true
            } else {
                false
            }
        })
    }

    @Test func `a first contact that becomes held keeps its new, when the later record does not repeat it`() throws {
        let (first, notFirst) = try Self.contacts()
        let app = try Subjects.observed("app-a")
        let drop = try Places.host("files.drop.example")
        let id = ConnectionID()
        let hold = HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: app, destination: drop, firstSeen: 0, firstContact: first)),
            .connection(Flow.record(
                id, subject: app, destination: drop, firstSeen: 0, lastSeen: 5, firstContact: notFirst,
                verdict: .hold, reason: .scored, hold: hold
            )),
        ])
        let line = try Self.held(bursts)
        #expect(line.firstContact == Burst.FirstContacts(forActor: .known(true), forMac: .known(true)))
        // The flowing burst it left is empty, and says nothing of a first contact.
        let flowing = try #require(bursts.first { $0.line == .flowing })
        #expect(flowing.connections == 0)
        #expect(flowing.firstContact == Burst.FirstContacts(forActor: .known(false), forMac: .known(false)))
    }

    @Test func `a connection that becomes stopped keeps its new too`() throws {
        let (first, notFirst) = try Self.contacts()
        let app = try Subjects.observed("app-a")
        let place = try Places.service("registry")
        let id = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: app, destination: place, firstSeen: 0, firstContact: first)),
            .connection(Flow.record(
                id, subject: app, destination: place, firstSeen: 0, lastSeen: 5, firstContact: notFirst,
                verdict: .stop, reason: .lockdown
            )),
        ])
        let stopped = try #require(bursts.first { $0.line == .stopped(reason: .lockdown) })
        #expect(stopped.firstContact.forActor == .known(true))
    }

    @Test func `an address that later gets its name takes the flags of the record that names it`() throws {
        let (first, notFirst) = try Self.contacts()
        let app = try Subjects.observed("app-a")
        let id = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                id, subject: app, destination: Places.address(.ipv4(203, 0, 113, 5)), firstSeen: 0,
                firstContact: first
            )),
            .connection(Flow.record(
                id, subject: app, destination: Places.host("files.drop.example"), firstSeen: 0, lastSeen: 5,
                firstContact: notFirst
            )),
        ])
        let named = try #require(bursts.first { $0.hosts.named.count == 1 })
        #expect(named.firstContact.forActor == .known(false))
    }

    @Test func `a record that names another actor takes its own flags`() throws {
        let (first, notFirst) = try Self.contacts()
        let one = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let place = try Places.service("registry")
        let id = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: one, destination: place, firstSeen: 0, firstContact: first)),
            .connection(Flow.record(
                id, subject: other, destination: place, firstSeen: 0, lastSeen: 5, firstContact: notFirst
            )),
        ])
        let moved = try #require(bursts.first { $0.subject.id == other.id })
        #expect(moved.firstContact.forActor == .known(false))
    }
}
