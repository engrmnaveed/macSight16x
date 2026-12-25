// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A destination that is not kept (`../decisions.md` #98): a browser's connection says who made it, when and how much
/// it carried, and a record of one that still holds where it went is refused, so nothing past the input can show it.
struct DestinationNotKeptTests {
    typealias Fixture = ConnectionActivityTests

    static let farEnd = Observed.known(Endpoint(address: .ipv4(203, 0, 113, 42), port: 443))

    static func contact(
        _ forActor: Observed<Bool>,
        _ forMac: Observed<Bool>
    ) throws -> ConnectionActivity.FirstContact {
        try ConnectionActivity.FirstContact(forActor: forActor, forMac: forMac)
    }

    static func activity(
        _ destination: Destination = .notKept,
        remote: Observed<Endpoint> = .unknown(.notReported),
        firstContact: ConnectionActivity.FirstContact? = nil
    ) throws -> ConnectionActivity {
        try Fixture.activity(
            subject: Subjects.observed("app-a"),
            destination: destination,
            firstContact: firstContact ?? contact(.unknown(.notReported), .unknown(.notReported)),
            remote: remote
        )
    }

    @Test func `a connection whose destination is not kept keeps its times and its bytes, and no place`() throws {
        let activity = try Self.activity()
        #expect(activity.destination == .notKept)
        #expect(activity.destination.naming == .notKept)
        #expect(activity.destination.claim == nil)
        #expect(activity.destination.category == nil)
        #expect(!activity.destination.ownerKnown)
        #expect(!activity.remote.isKnown)
        #expect(!activity.firstContact.forActor.isKnown)
        #expect(!activity.firstContact.forMac.isKnown)
        #expect(activity.bytes == .known(ByteCounts(sent: 1000, received: 2000)))
        #expect(activity.firstSeen == SampleTime.at(10, 1))
    }

    @Test(arguments: UnknownReason.allCases)
    func `either reason for not knowing the far end or the first contact is taken`(_ reason: UnknownReason) throws {
        let none = try Self.contact(.unknown(reason), .unknown(reason))
        #expect(throws: Never.self) { try Self.activity(remote: .unknown(reason), firstContact: none) }
    }

    @Test func `a far end given for a destination that is not kept is refused`() {
        #expect(throws: InputRefusal.factGivenForDestinationNotKept) { try Self.activity(remote: Self.farEnd) }
    }

    @Test(arguments: [
        (Observed<Bool>.known(true), Observed<Bool>.known(true)),
        (.known(false), .known(false)),
        (.known(false), .unknown(.notReported)),
        (.unknown(.notReported), .known(false)),
    ])
    func `a first contact worked out for a destination that is not kept is refused`(
        _ forActor: Observed<Bool>,
        _ forMac: Observed<Bool>
    ) throws {
        let contact = try Self.contact(forActor, forMac)
        #expect(throws: InputRefusal.factGivenForDestinationNotKept) { try Self.activity(firstContact: contact) }
    }

    @Test func `a claimed name, a category or an owner for a destination that is not kept is refused`() throws {
        let claim = try Destination.ClaimedName(
            host: DestinationTests.host("cdn.example"),
            source: .tlsClientHello,
            mayBeCover: false
        )
        let carrying = try [
            Destination(naming: .notKept, claim: claim, category: nil, ownerKnown: false),
            Destination(naming: .notKept, claim: nil, category: CategoryKey("content-delivery"), ownerKnown: false),
            Destination(naming: .notKept, claim: nil, category: nil, ownerKnown: true),
        ]
        for destination in carrying {
            #expect(throws: InputRefusal.factGivenForDestinationNotKept) { try Self.activity(destination) }
        }
    }

    /// Another account's connection names no site, and one that is not kept names less.
    @Test func `another account's connection may be one whose destination is not kept`() throws {
        let other = try Subject(
            id: ActorID(),
            session: nil,
            kind: .app,
            name: .observed(ObservedString("app-a")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: .another
        )
        #expect(throws: Never.self) {
            try Flow.record(subject: other, destination: .notKept, firstSeen: 0, end: 1)
        }
    }

    /// Only `ofBrowser` says that a browser connected: no other destination does, and it is held to the same rules.
    @Test func `that a browser connected is said of one destination alone, which keeps no place either`() throws {
        #expect(Destination.ofBrowser.isOfBrowser && Destination.ofBrowser.naming == .notKept)
        #expect(Destination.ofBrowser != .notKept)
        let others = try GeneratedStream.Maker.destinations().filter { $0 != .ofBrowser }
            + [Destination(naming: .notKept, claim: nil, category: nil, ownerKnown: false)]
        #expect(others.contains(.notKept) && others.allSatisfy { !$0.isOfBrowser })
        #expect(try Self.activity(.ofBrowser).destination == .ofBrowser)
        #expect(throws: InputRefusal.factGivenForDestinationNotKept) {
            try Self.activity(.ofBrowser, remote: Self.farEnd)
        }
    }

    /// A connection inside a session is the agent's or the bot's, a browser it drives included, and of another
    /// account's programs nothing is said. A source that calls one a browser's anyway is not believed, and the
    /// connection still counts, as one whose destination is not kept.
    @Test func `a browser's connection is said to be one only of the person's own app, outside a session`() throws {
        let actor = ActorID()
        for (subject, expected) in try [
            (Actors.app("app-a"), Destination.ofBrowser),
            (Actors.agent(actor, session: SessionID()), .notKept),
            (Actors.otherAccount(actor), .notKept),
        ] {
            let record = Record(subject, .ofBrowser)
            #expect(try record.activity().destination == expected)
            #expect(try Ledgers.only(Ledgers.day(of: [record])).destination == expected)
            // It is counted all the same.
            let today = try ActorsToday([record.input])
            #expect(today.actor(subject)?.connections.exact == 1 && today.actor(subject)?.sum.notKept == 1)
            // And it is held to the same rules: nothing of the place may come with it.
            #expect(throws: InputRefusal.factGivenForDestinationNotKept) {
                try record.with { $0.remote = Self.farEnd }.activity()
            }
        }
    }

    /// That Sight treats a session as a browser is said of a session of the person's own and of nothing else, and a
    /// connection of one is held to the same rules.
    @Test func `a session treated as a browser is said to be one only of a session of the person's own`() throws {
        #expect(Destination.ofBrowsersSession.isOfBrowser && Destination.ofBrowsersSession.naming == .notKept)
        #expect(![.ofBrowser, .notKept].contains(Destination.ofBrowsersSession))
        let actor = ActorID()
        for (subject, expected) in try [
            (Actors.agent(actor, session: SessionID()), Destination.ofBrowsersSession),
            (Actors.agent(actor, session: SessionID(), account: .another), .notKept),
            (Actors.app("app-a"), .notKept),
            (Actors.otherAccount(actor), .notKept),
        ] {
            let record = Record(subject, .ofBrowsersSession)
            #expect(try record.activity().destination == expected)
            #expect(throws: InputRefusal.factGivenForDestinationNotKept) {
                try record.with { $0.remote = Self.farEnd }.activity()
            }
            let today = try ActorsToday([record.input])
            #expect(today.actor(subject)?.connections.exact == 1 && today.actor(subject)?.isBrowser == false)
        }
    }

    @Test func `printing it shows the placeholders`() throws {
        #expect("\(Destination.notKept)" == "<destination>")
        #expect("\(Destination.Naming.notKept)" == "<destination naming>")
        #expect(try "\(Self.activity())" == "<connection>")
    }
}
