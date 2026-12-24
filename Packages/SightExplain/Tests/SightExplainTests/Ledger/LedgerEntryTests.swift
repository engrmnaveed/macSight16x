// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What an entry refuses when it is made from parts, as the store's roll-up will make one.
struct LedgerEntryTests {
    /// The parts of an entry: by default of three connections to one service, two of them named by a host.
    struct Parts {
        var destination: Destination
        var account = Subject.Account.person
        var users: LedgerUsers
        var connections = LedgerCounted.exact(3)
        var openConnections = 1
        var bytes = LedgerBytes(sent: .exact(1), received: .atLeast(2))
        var firstSeen = Clock.at(10)
        var lastActivity = Clock.at(20)
        var notKnownOutbound = 3
        var groups = [LedgerDecisions.Group(
            verdict: .note, reason: .inScopeNew, hold: nil, isOpen: true, connections: 3
        )]
        var kept: LedgerEntry.Kept?

        init() throws {
            destination = try Places.service("svc-a")
            users = try LedgerUsers(named: [Self.user(2, isOpenNow: true)], leftOut: 1)
            kept = try LedgerEntry.Kept(
                hosts: LedgerHosts(
                    named: [Self.host("api.a.example", 2)],
                    leftOut: 0,
                    notNamed: LedgerEndpoints(named: [Self.end(1)], leftOut: 0, notKnown: 0)
                ),
                firstContact: LedgerFirstContact(
                    forActor: .first(Clock.at(10)), forMac: .first(Clock.at(12)), noted: 1
                )
            )
        }

        static func user(
            _ connections: Int,
            of subject: Subject? = nil,
            seen: Double = 10,
            lastSeen: Double = 20,
            isOpenNow: Bool = false
        ) throws -> LedgerUser {
            try LedgerUser(
                subject: subject ?? Actors.app("app-a"),
                connections: connections,
                firstSeen: Clock.at(seen),
                lastSeen: Clock.at(lastSeen),
                isOpenNow: isOpenNow
            )
        }

        static func end(_ connections: Int, last: UInt8 = 7) -> LedgerEndpoint {
            LedgerEndpoint(
                endpoint: Endpoint(address: .ipv4(198, 51, 100, last), port: 443), connections: connections
            )
        }

        static func host(_ name: String, _ connections: Int, seen: Double = 10) throws -> LedgerHost {
            try LedgerHost(
                host: DestinationTests.host(name),
                connections: connections,
                firstSeen: Clock.at(seen),
                endpoints: LedgerEndpoints(named: [], leftOut: 0, notKnown: connections)
            )
        }

        mutating func setHosts(
            _ named: [LedgerHost] = [],
            leftOut: Int = 0,
            ends: [LedgerEndpoint] = [],
            endsLeftOut: Int = 0,
            notKnown: Int = 0
        ) throws {
            kept = try LedgerEntry.Kept(
                hosts: LedgerHosts(
                    named: named,
                    leftOut: leftOut,
                    notNamed: LedgerEndpoints(named: ends, leftOut: endsLeftOut, notKnown: notKnown)
                ),
                firstContact: #require(kept).firstContact
            )
        }

        mutating func setContact(_ actor: LedgerContact, _ mac: LedgerContact, noted: Int = 0) throws {
            kept = try LedgerEntry.Kept(
                hosts: #require(kept).hosts,
                firstContact: LedgerFirstContact(forActor: actor, forMac: mac, noted: noted)
            )
        }

        mutating func setUsers(_ counts: [Int], leftOut: Int = 0, seen: Double = 10) throws {
            users = try LedgerUsers(named: counts.map { try Self.user($0, seen: seen) }, leftOut: leftOut)
        }

        func entry() throws -> LedgerEntry {
            try LedgerEntry(
                destination: destination,
                account: account,
                users: users,
                connections: connections,
                openConnections: openConnections,
                bytes: bytes,
                firstSeen: firstSeen,
                lastActivity: lastActivity,
                notKnownOutbound: notKnownOutbound,
                decisions: LedgerDecisions(groups),
                kept: kept
            )
        }
    }

    @Test func `parts that agree make an entry`() throws {
        let entry = try Parts().entry()
        #expect(try entry.place == LedgerPlace(Places.service("svc-a"), account: .person))
        #expect(entry.decisions.withoutHold.noted == 3)
        var bare = try Parts()
        bare.destination = .notKept
        bare.kept = nil
        #expect(try bare.entry().place.site == .notKept)
        bare.destination = .ofBrowser
        #expect(try bare.entry().place.site == .browsers)
        // Connections that may not be all there were, with amounts that say so.
        var some = try Parts()
        some.connections = .atLeast(3)
        for sent in [LedgerAmount.atLeast(1), .notKnown(.notReported)] {
            some.bytes = LedgerBytes(sent: sent, received: .atLeast(2))
            #expect(try some.entry().bytes.sent == sent)
        }
    }
}

extension LedgerEntryTests {
    /// Of the actor's and this Mac's, whichever is not known or came later.
    @Test(arguments: [
        (LedgerContact.notKnown(.notCovered), LedgerContact.first(Clock.at(10))),
        (.first(Clock.at(12)), .first(Clock.at(10))),
        (.first(Clock.at(12)), .notKnown(.notReported)),
        (.first(Clock.at(12)), .seenBefore),
        (.seenBefore, .notKnown(.notReported)),
    ])
    func `an entry takes any first contacts its connections can give`(
        _ actor: LedgerContact, _ mac: LedgerContact
    ) throws {
        var parts = try Parts()
        try parts.setContact(actor, mac)
        #expect(try parts.entry().kept?.firstContact.forMac == mac)
    }

    /// One change that makes the parts contradict each other, and what is said of it.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let refusal: LedgerRefusal
        let change: @Sendable (inout Parts) throws -> Void

        init(
            _ refusal: LedgerRefusal,
            _ testDescription: String,
            _ change: @escaping @Sendable (inout Parts) throws -> Void
        ) {
            self.refusal = refusal
            self.testDescription = testDescription
            self.change = change
        }
    }

    static let counts: [Case] = [
        Case(.noConnection, "no connection") { $0.connections = .exact(0) },
        Case(.noConnection, "at least none") { $0.connections = .atLeast(0) },
        Case(.countNotPositive, "a user with no connection") { try $0.setUsers([3, 0]) },
        Case(.countNotPositive, "fewer than none left out") { try $0.setUsers([4], leftOut: -1) },
        Case(.countNotPositive, "fewer than none open") { $0.openConnections = -1 },
        Case(.countNotPositive, "a decision for no connection") { $0.groups[0] = LedgerDecisions.Group(
            verdict: nil, reason: nil, hold: nil, isOpen: false, connections: 0
        ) },
        Case(.countsDisagree, "more open than there are") { $0.openConnections = 4 },
        Case(.countsDisagree, "more of an unknown direction than there are") { $0.notKnownOutbound = 4 },
        Case(.countsDisagree, "more users there now than connections open") {
            $0.users = try LedgerUsers(
                named: [Parts.user(1, isOpenNow: true), Parts.user(2, isOpenNow: true)], leftOut: 0
            )
        },
        Case(.countsDisagree, "users that add up to fewer") { try $0.setUsers([2]) },
        Case(.countsDisagree, "users that add up past what a count holds") { try $0.setUsers([.max, 3]) },
        Case(.countsDisagree, "decisions that add up to more") { $0.groups.append(LedgerDecisions.Group(
            verdict: nil, reason: nil, hold: .waiting, isOpen: false, connections: 1
        )) },
        Case(.countsDisagree, "more open in holds than there are") { $0.groups = [LedgerDecisions.Group(
            verdict: .hold, reason: nil, hold: .waiting, isOpen: true, connections: 3
        )] },
        Case(.countsDisagree, "hosts that add up to fewer") { try $0.setHosts([Parts.host("api.a.example", 2)]) },
        Case(.countsDisagree, "a host's addresses that add up to more") {
            let host = try LedgerHost(
                host: DestinationTests.host("api.a.example"),
                connections: 3,
                firstSeen: Clock.at(10),
                endpoints: LedgerEndpoints(named: [Parts.end(3)], leftOut: 1, notKnown: 0)
            )
            try $0.setHosts([host])
        },
        Case(.countsDisagree, "more first contacts noted than notes") {
            try $0.setContact(.first(Clock.at(10)), .seenBefore, noted: 4)
        },
        Case(.leastOfNothing, "at least nothing sent") { $0.bytes = LedgerBytes(sent: .atLeast(0), received: .exact(1))
        },
        Case(.leastOfNothing, "at least nothing received") {
            $0.bytes = LedgerBytes(sent: .exact(1), received: .atLeast(0))
        },
        Case(.exactOfSome, "exactly so much sent by connections that may not be all") { $0.connections = .atLeast(3) },
        Case(.exactOfSome, "exactly nothing received by connections that may not be all") {
            $0.connections = .atLeast(3)
            $0.bytes = LedgerBytes(sent: .atLeast(1), received: .exact(0))
        },
    ]

    static let places: [Case] = [
        Case(.claimGiven, "a claimed name") {
            $0.destination = try Places.address(.ipv4(203, 0, 113, 1), claim: "github.example")
        },
        Case(.hostGivenWithService, "a service with one host") {
            $0.destination = try Places.service("svc-a", host: "api.a.example")
        },
        Case(.keptDisagreesWithDestination, "hosts of a destination that is not kept") { $0.destination = .notKept },
        Case(.keptDisagreesWithDestination, "hosts of a browser's destination") { $0.destination = .ofBrowser },
        Case(.keptDisagreesWithDestination, "a destination that is kept with no hosts") { $0.kept = nil },
        Case(.keptDisagreesWithDestination, "a category of a destination that is not kept") {
            $0.kept = nil
            $0.destination = try Destination(
                naming: .notKept, claim: nil, category: CategoryKey("messaging"), ownerKnown: false
            )
        },
        Case(.keptDisagreesWithDestination, "a known owner of a destination that is not kept") {
            $0.kept = nil
            $0.destination = Destination(naming: .notKept, claim: nil, category: nil, ownerKnown: true)
        },
        Case(.hostNotOfDestination, "another host than the destination") {
            $0.destination = try Places.host("files.drop.example")
            try $0.setHosts([Parts.host("api.a.example", 3)])
        },
        Case(.hostNotOfDestination, "a host with connections that named none") {
            $0.destination = try Places.host("api.a.example")
        },
        Case(.hostNotOfDestination, "a host of an address") {
            $0.destination = try Places.address(.ipv4(198, 51, 100, 7))
        },
        Case(.hostNotOfDestination, "hosts left out of an address") {
            $0.destination = try Places.address(.ipv4(198, 51, 100, 7))
            try $0.setHosts(leftOut: 3)
        },
        Case(.hostNotOfDestination, "another address than the destination") {
            $0.destination = try Places.address(.ipv4(198, 51, 100, 8))
            try $0.setHosts(ends: [Parts.end(3)])
        },
        Case(.hostNotOfDestination, "a host of this Mac") { $0.destination = Places.thisMac(5432) },
        Case(.namedForAnotherAccount, "a site of another account's") {
            $0.account = .another
            $0.users = LedgerUsers(named: [], leftOut: 3)
        },
        Case(.namedForAnotherAccount, "a user of another account's") {
            $0.account = .another
            $0.destination = try Places.address(.ipv4(198, 51, 100, 7))
            try $0.setHosts(ends: [Parts.end(3)])
        },
        Case(.namedForAnotherAccount, "that another account's program is a browser") {
            $0.account = .another
            $0.users = LedgerUsers(named: [], leftOut: 3)
            $0.destination = .ofBrowser
            $0.kept = nil
        },
        Case(.namedForAnotherAccount, "another account's program among the person's") {
            $0.users = try LedgerUsers(named: [Parts.user(3, of: Actors.otherAccount())], leftOut: 0)
        },
    ]

    static let lists: [Case] = [
        Case(.listedTwice, "one user twice") {
            let user = $0.users.named[0]
            $0.users = LedgerUsers(named: [user, user], leftOut: 0)
            $0.connections = .exact(4)
        },
        Case(.listedTwice, "one host twice") {
            try $0.setHosts([Parts.host("api.a.example", 2), Parts.host("api.a.example", 1)])
        },
        Case(.listedTwice, "one address twice") { try $0.setHosts(ends: [Parts.end(2), Parts.end(1)]) },
        Case(.firstContactsDisagree, "a first contact for this Mac where every actor had been there") {
            try $0.setContact(.seenBefore, .first(Clock.at(10)))
        },
        Case(.firstContactsDisagree, "a first contact noted where no actor's is known") {
            try $0.setContact(.notKnown(.notReported), .first(Clock.at(10)), noted: 1)
        },
        Case(.firstContactsDisagree, "a first contact noted where there was none") {
            try $0.setContact(.seenBefore, .seenBefore, noted: 1)
        },
        Case(.timesDisagree, "a last activity before the first sighting") { $0.lastActivity = Clock.at(9) },
        Case(.timesDisagree, "a time that is not a number") { $0.lastActivity = Date(timeIntervalSince1970: .nan) },
        Case(.timesDisagree, "a user seen before the first sighting") { try $0.setUsers([3], seen: 9) },
        Case(.timesDisagree, "a user last seen before it was first seen") {
            $0.users = try LedgerUsers(named: [Parts.user(3, seen: 15, lastSeen: 14)], leftOut: 0)
        },
        Case(.timesDisagree, "a user last seen after the last activity") {
            $0.users = try LedgerUsers(named: [Parts.user(3, lastSeen: 21)], leftOut: 0)
        },
        Case(.timesDisagree, "a user's last sighting that is not a number") {
            $0.users = try LedgerUsers(named: [Parts.user(3, lastSeen: .nan)], leftOut: 0)
        },
        Case(.timesDisagree, "a host seen after the last activity") {
            try $0.setHosts([Parts.host("api.a.example", 3, seen: 21)])
        },
        Case(.timesDisagree, "a first contact after the last activity") {
            try $0.setContact(.first(Clock.at(21)), .seenBefore)
        },
    ]

    @Test(arguments: counts + places + lists)
    func `parts that contradict each other are refused, and it is said which`(_ item: Case) throws {
        var parts = try Parts()
        try item.change(&parts)
        #expect(throws: item.refusal) { try parts.entry() }
    }

    @Test func `every refusal has a case above`() {
        #expect(Set((Self.counts + Self.places + Self.lists).map(\.refusal)) == Set(LedgerRefusal.allCases))
    }

    @Test func `groups of decisions that say the same are one`() throws {
        let group = LedgerDecisions.Group(verdict: .stop, reason: .never, hold: nil, isOpen: false, connections: 1)
        let other = LedgerDecisions.Group(verdict: .stop, reason: .lockdown, hold: nil, isOpen: true, connections: 2)
        #expect(try LedgerDecisions([group, other]).withoutHold.stopped == 3)
        #expect(try LedgerDecisions([group, other]) == LedgerDecisions([other, group]))
        #expect(throws: LedgerRefusal.countsDisagree) {
            try LedgerDecisions([group, LedgerDecisions.Group(
                verdict: nil, reason: nil, hold: nil, isOpen: false, connections: .max
            )])
        }
    }
}
