// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What every actor's connections add up to today: each counted once, as it now stands, with what is not known never
/// told as zero.
struct ActorsTodayTests {
    static func bytes(_ sent: UInt64, _ received: UInt64 = 0) -> Observed<ByteCounts> {
        .known(ByteCounts(sent: sent, received: received))
    }

    static func contact(_ new: Observed<Bool>) throws -> ConnectionActivity.FirstContact {
        try ConnectionActivity.FirstContact(forActor: new, forMac: .unknown(.notReported))
    }

    static func only(_ inputs: [BurstGrouper.Input]) throws -> ActorToday {
        let today = ActorsToday(inputs)
        #expect(today.actors.count == 1)
        return try #require(today.actors.first)
    }

    @Test func `a connection counts once, with what its latest record says it sent`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        let actor = try Self.only([
            .connection(Flow.record(id, subject: app, destination: place, bytes: Self.bytes(10), firstSeen: 0)),
            .connection(Flow.record(
                id, subject: app, destination: place, bytes: Self.bytes(400), firstSeen: 0, lastSeen: 5
            )),
            .connection(Flow.record(
                id, subject: app, destination: place, bytes: Self.bytes(900), firstSeen: 0, end: 9
            )),
            Marks.watermark(20),
        ])
        #expect(actor.connections.exact == 1)
        #expect(actor.totals.services.exact == 1)
        #expect(actor.totals.sent.exact == 900)
        #expect(actor.keepsDestinations)
    }

    /// A service is one however many hosts and addresses it was reached by, as the timeline has it. An address with no
    /// name is no service (`Destination.Naming.counted`).
    @Test func `places are told apart as the timeline tells them`() throws {
        let app = try Subjects.observed("app-a")
        let actor = try Self.only([
            Flow.ended(app, Places.service("svc-a", host: "api.a.example"), from: 0, to: 1),
            Flow.ended(app, Places.service("svc-a", host: "cdn.a.example"), from: 2, to: 3),
            Flow.ended(app, Places.host("api.b.example"), from: 4, to: 5),
            Flow.ended(app, Places.address(.ipv4(203, 0, 113, 1)), from: 6, to: 7),
            Flow.ended(app, Places.thisMac(5432), from: 8, to: 9),
        ])
        #expect(actor.connections.exact == 5)
        #expect(actor.totals.services.exact == 3 && actor.totals.addresses.exact == 1)
    }

    @Test func `a new place is counted once, by the record that first named it`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        let actor = try Self.only([
            .connection(Flow.record(
                id, subject: app, destination: place, firstSeen: 0, firstContact: Self.contact(.known(true))
            )),
            // The later record does not repeat it, and a second connection to the same place is no first contact.
            .connection(Flow.record(id, subject: app, destination: place, firstSeen: 0, end: 4)),
            Flow.ended(app, place, from: 5, to: 6),
            Flow.ended(app, Places.service("svc-b"), from: 5, to: 6),
        ])
        #expect(actor.totals.services.exact == 2)
        #expect(actor.totals.newServices.exact == 1)
    }

    /// A connection open when the day began shows that the place was reached before it, whatever its records say.
    @Test func `a place first contacted before the day is not new today`() throws {
        let app = try Subjects.observed("app-a")
        func new(from start: Double, _ answer: Observed<Bool>) throws -> Observed<Int> {
            let id = ConnectionID()
            let (first, second) = try (Places.service("svc-a"), Places.service("svc-b"))
            return try Self.only([
                .connection(Flow.record(
                    id, subject: app, destination: first, firstSeen: start, lastSeen: 0,
                    firstContact: Self.contact(answer)
                )),
                // Named again in the day, by a record that says whether that place was new.
                .connection(Flow.record(
                    id, subject: app, destination: second, firstSeen: start, end: 9,
                    firstContact: Self.contact(answer)
                )),
            ]).totals.newServices.value
        }
        #expect(try new(from: 0, .known(true)) == .known(1))
        #expect(try new(from: -1, .known(true)) == .known(0))
        #expect(try new(from: -1, .unknown(.notReported)) == .known(0))
    }

    /// Why the port is not known is no part of where a connection went, as with an address that has no name.
    @Test func `a port of this Mac that is not known is one place, whatever the reason`() throws {
        let app = try Subjects.observed("app-a")
        let places = [UnknownReason.notReported, .notCovered].map { reason in
            Destination(
                naming: .thisMac(name: nil, port: .unknown(reason)), claim: nil, category: nil, ownerKnown: false
            )
        }
        let one = try Self.only(places.map { try Flow.ended(app, $0, from: 0, to: 1) })
        #expect(one.connections.exact == 2 && one.totals.services.exact == 1)
        let two = try Self.only((places + [Places.thisMac(5432)]).map { try Flow.ended(app, $0, from: 0, to: 1) })
        #expect(two.totals.services.exact == 2)
    }

    @Test func `whether a place was new, once not known, leaves the count of new ones a lower bound`() throws {
        let app = try Subjects.observed("app-a")
        let known = try Flow.record(
            subject: app, destination: Places.service("svc-a"), firstSeen: 0, end: 1,
            firstContact: Self.contact(.known(true))
        )
        let notKnown = try Flow.record(
            subject: app, destination: Places.service("svc-b"), firstSeen: 0, end: 1,
            firstContact: Self.contact(.unknown(.notReported))
        )
        let some = try Self.only([.connection(known), .connection(notKnown)])
        #expect(some.totals.services.exact == 2)
        #expect(some.totals.newServices.value == .known(1))
        #expect(some.totals.newServices.exact == nil)
        #expect(try Self.only([.connection(notKnown)]).totals.newServices.value == .unknown(.notReported))
    }

    @Test func `a connection with no count leaves what was sent a lower bound, and none known is never zero`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        for reason in [UnknownReason.notCovered, .notReported] {
            let blind = try Flow.record(
                subject: app, destination: place, bytes: .unknown(reason), firstSeen: 0, end: 1
            )
            let none = try Self.only([.connection(blind)])
            #expect(none.totals.sent.value == .unknown(reason))
            #expect(none.totals.services.exact == 1)
            let some = try Self.only([.connection(blind), Flow.ended(app, place, from: 2, to: 3)])
            #expect(some.totals.sent.value == .known(100))
            #expect(some.totals.sent.exact == nil)
        }
    }

    @Test func `one connection only sampled makes every figure that counts it a lower bound`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let actor = try Self.only([
            Flow.ended(app, place, from: 0, to: 1),
            SampleDay.record(
                app, place, bytes: .unknown(.notCovered), from: Clock.at(2), seen: Clock.at(3), sampled: true
            ),
        ])
        #expect(actor.connections.value == .known(2) && actor.connections.exact == nil)
        #expect(actor.totals.services.value == .known(1) && actor.totals.services.exact == nil)
        #expect(actor.totals.sent.exact == nil)
    }

    /// Decision 98 and the owner's ruling of 16 December 2026: a browser's connections are counted, and never as
    /// places. So are those of a program that could not be told from one in time.
    @Test(arguments: [Destination.ofBrowser, .notKept])
    func `places that are not kept are connections and no service, and never zero services`(
        _ destination: Destination
    ) throws {
        let app = try Subjects.observed("app-a")
        let actor = try Self.only([
            Flow.ended(app, destination, from: 0, to: 1),
            Flow.ended(app, destination, from: 2, to: 3),
        ])
        #expect(!actor.keepsDestinations)
        #expect(actor.connections.exact == 2)
        #expect(actor.totals.services.value == .unknown(.notCovered))
        #expect(actor.totals.newServices.value == .unknown(.notCovered))
        #expect(actor.totals.sent.exact == 200)
    }

    /// A place that is not kept does not say that its program is a browser: only the input does, by the latest record
    /// of a connection, and never of another account's program.
    @Test func `only a program that Sight knows to be a browser is one`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        #expect(try Self.only([Flow.ended(app, .ofBrowser, from: 0, to: 1)]).isBrowser)
        #expect(try Self.only([
            Flow.ended(app, .notKept, from: 0, to: 1),
            Flow.ended(app, .ofBrowser, from: 2, to: 3),
        ]).isBrowser)
        #expect(try !Self.only([Flow.ended(app, .notKept, from: 0, to: 1)]).isBrowser)
        #expect(try !Self.only([Flow.ended(app, place, from: 0, to: 1)]).isBrowser)
        let id = ConnectionID()
        func records(_ first: Destination, then second: Destination) throws -> [BurstGrouper.Input] {
            try [
                .connection(Flow.record(id, subject: app, destination: first, firstSeen: 0)),
                .connection(Flow.record(id, subject: app, destination: second, firstSeen: 0, end: 5)),
            ]
        }
        #expect(try Self.only(records(.notKept, then: .ofBrowser)).isBrowser)
        #expect(try !Self.only(records(.ofBrowser, then: .notKept)).isBrowser)
        let other = try Subject(
            id: app.id, session: nil, kind: .app, name: app.name, basis: app.basis, account: .another
        )
        #expect(try !Self.only([Flow.ended(other, .ofBrowser, from: 0, to: 1)]).isBrowser)
        let agent = try Subjects.registered("Claude Code")
        #expect(try !Self.only([Flow.ended(agent, .ofBrowser, from: 0, to: 1)]).isBrowser)
    }

    @Test func `two sessions of one agent are two actors, and so is one actor under two accounts`() throws {
        let place = try Places.address(.ipv4(203, 0, 113, 1))
        let first = try Subjects.registered("Claude Code")
        let second = try Subject(
            id: first.id, session: SessionID(), kind: .agent, name: first.name, basis: first.basis
        )
        let app = try Subjects.observed("app-a")
        let other = try Subject(
            id: app.id, session: nil, kind: .app, name: app.name, basis: app.basis, account: .another
        )
        let today = try ActorsToday([first, second, app, other].map { try Flow.ended($0, place, from: 0, to: 1) })
        #expect(today.actors.count == 4)
        for subject in [first, second, app, other] {
            #expect(today.actor(subject)?.connections.exact == 1)
            #expect(today.actor(subject)?.subject == subject)
        }
        #expect(try today.actor(Subjects.observed("app-a")) == nil)
    }

    @Test func `an actor is named as its latest record names it`() throws {
        let early = try Subjects.registered("Claude Code")
        let late = try Subject(
            id: early.id,
            session: early.session,
            kind: .agent,
            name: .observed(ObservedString("claude")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
        let place = try Places.service("svc-a")
        let inputs = try [Flow.ended(late, place, from: 5, to: 6), Flow.ended(early, place, from: 0, to: 1)]
        #expect(try Self.only(inputs).subject.name == late.name)
    }

    @Test func `the inputs may come in any order`() throws {
        var random = SplitMix(seed: 7)
        let day = try SampleDay()
        let inputs = day.inputs + [.watermark(SampleTime.watermark(SampleTime.now))]
        let expected = ActorsToday(inputs)
        for _ in 0 ..< 5 {
            let shuffled = ActorsToday(inputs.shuffled(using: &random))
            #expect(Set(shuffled.actors.map(\.subject.id)) == Set(expected.actors.map(\.subject.id)))
            for actor in expected.actors {
                let other = shuffled.actor(actor.subject)
                #expect(other?.totals == actor.totals && other?.connections == actor.connections)
                #expect(other?.latestActivity == actor.latestActivity && other?.isOnlineNow == actor.isOnlineNow)
            }
        }
    }

    // MARK: What counts as activity

    @Test func `opening, closing and carrying more are activity, and a later sighting alone is not`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        func record(
            _ sent: Observed<ByteCounts>,
            seen: Double,
            end: Double? = nil
        ) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: app, destination: place, bytes: sent, firstSeen: 10, lastSeen: seen, end: end
            ))
        }
        let opened = try record(Self.bytes(0), seen: 10)
        #expect(try Self.only([opened]).latestActivity == Clock.at(10))
        let quiet = try [opened, record(Self.bytes(0), seen: 50)]
        #expect(try Self.only(quiet).latestActivity == Clock.at(10))
        let busy = try quiet + [record(Self.bytes(70), seen: 80)]
        #expect(try Self.only(busy).latestActivity == Clock.at(80))
        let quietAgain = try busy + [record(.unknown(.notReported), seen: 90), record(Self.bytes(70), seen: 95)]
        #expect(try Self.only(quietAgain).latestActivity == Clock.at(80))
        let closed = try quietAgain + [record(Self.bytes(70), seen: 100, end: 120)]
        #expect(try Self.only(closed).latestActivity == Clock.at(120))
        // Seen for the first time when it had already carried something: it moved no later than this sighting.
        #expect(try Self.only([record(Self.bytes(5), seen: 60)]).latestActivity == Clock.at(60))
        // All of it was seen as it happened, with no gap between.
        for inputs in [[opened], quiet, busy, quietAgain, closed] {
            #expect(try Self.only(inputs).latestSeen == Self.only(inputs).latestActivity)
        }
    }

    @Test func `the latest gap's end is of either stream`() throws {
        #expect(ActorsToday([Marks.watermark(0)]).latestGapEnd == nil)
        let gaps = try [Marks.gap(0, 50), Marks.gap(60, 70, stream: .processes), Marks.gap(10, 20)]
        #expect(ActorsToday(gaps).latestGapEnd == Clock.at(70))
    }
}

/// Apps, macOS and other accounts.
extension ActorsTodayTests {
    @Test func `the Apps row counts what it lists, another account's program among it, and no one else`() throws {
        let place = try Places.address(.ipv4(203, 0, 113, 1))
        let app = try Subjects.observed("app-a")
        let program = try Subjects.observed("tool-a", kind: .program)
        let notKnown = try Subjects.notKnown()
        let others = try [
            Subjects.registered("Claude Code"), Subjects.bot("bot-a"), Subjects.system(), Agents.possible("maybe-a"),
            Subject(
                id: ActorID(), session: nil, kind: .program, name: program.name, basis: program.basis,
                account: .another
            ),
        ]
        // Each a second after the one before: two that began at one moment are ordered by their identifiers alone.
        let inputs = try ([app, program] + others).enumerated().map { second, subject in
            try Flow.ended(subject, place, from: Double(second), to: Double(second) + 1)
        }
        let today = ActorsToday(inputs + [Marks.watermark(20)])
        #expect(today.apps.map(\.subject.id) == [app, program].map(\.id))
        #expect(today.otherAccounts.map(\.subject) == [others[4]])
        #expect(today.appsRow.map(\.subject.id) == [app, program, others[4]].map(\.id))
        #expect(today.appsSummary?.apps.exact == 3)
        #expect(today.appsSummary?.onlineNow.exact == 0)
        #expect(today.appsSummary?.totals.addresses.exact == 1, "one place three programs reached is one")
        #expect(today.appsSummary?.totals.sent.exact == 300)
        #expect(today.macOS?.sent.exact == 100)
        // One Sight knows nothing about may be several apps.
        let withNotKnown = try ActorsToday(inputs + [Flow.ended(notKnown, place, from: 0, to: 1), Marks.watermark(20)])
        #expect(withNotKnown.apps.count == 3)
        #expect(withNotKnown.appsSummary?.apps.value == .known(4) && withNotKnown.appsSummary?.apps.exact == nil)
        // So may one of another account's.
        let anothers = try Subject(
            id: notKnown.id, session: nil, kind: .notKnown, name: notKnown.name, basis: notKnown.basis,
            account: .another
        )
        let alone = try ActorsToday([Flow.ended(anothers, place, from: 0, to: 1), Marks.watermark(20)])
        #expect(alone.appsSummary?.apps.value == .known(1) && alone.appsSummary?.apps.exact == nil)
    }

    /// The row then has figures of its own, as with any app: it lists one program, whose place has no name.
    @Test func `another account's program alone is counted, and online while it is connected`() throws {
        let app = try Subjects.observed("app-a")
        let other = try Subject(
            id: app.id, session: nil, kind: .app, name: app.name, basis: app.basis, account: .another
        )
        let open = try BurstGrouper.Input.connection(Flow.record(
            subject: other, destination: Places.address(.ipv4(203, 0, 113, 1)), firstSeen: 0
        ))
        let row = try #require(ActorsToday([open, Marks.watermark(10)]).appsSummary)
        #expect(row.apps.exact == 1 && row.onlineNow.exact == 1)
        #expect(row.totals.services.exact == 0 && row.totals.addresses.exact == 1)
    }

    @Test func `with no app, no macOS and no other account there is nothing to say of them`() {
        let today = ActorsToday([Marks.watermark(0)])
        #expect(today.appsSummary == nil && today.macOS == nil)
        #expect(today.apps.isEmpty && today.otherAccounts.isEmpty && today.appsRow.isEmpty && today.actors.isEmpty)
    }

    @Test func `apps come by what they sent, one not known last, and ties as they first appeared`() throws {
        let place = try Places.service("svc-a")
        let names = ["app-a", "app-b", "app-c", "app-d", "app-e"]
        let sent: [Observed<ByteCounts>] = [
            Self.bytes(5), .unknown(.notReported), Self.bytes(9), Self.bytes(5), .unknown(.notCovered),
        ]
        let inputs = try zip(names, sent).enumerated().map { index, pair in
            try BurstGrouper.Input.connection(Flow.record(
                subject: Subjects.observed(pair.0), destination: place, bytes: pair.1,
                firstSeen: Double(index), end: Double(index)
            ))
        }
        let order = ActorsToday(inputs).apps.map { actor in
            if case let .observed(name) = actor.subject.name {
                name.untrusted
            } else {
                ""
            }
        }
        #expect(order == ["app-c", "app-a", "app-d", "app-b", "app-e"])
    }

    @Test func `online now is not known until the connection stream has been read`() throws {
        let app = try Subjects.observed("app-a")
        let open = try BurstGrouper.Input.connection(Flow.record(
            subject: app, destination: Places.service("svc-a"), firstSeen: 0
        ))
        #expect(ActorsToday([open, Marks.watermark(10)]).appsSummary?.onlineNow.exact == 1)
        let notRead = Watermark(connections: .unknown(.notReported), processes: .known(Clock.at(10)), now: Clock.at(10))
        #expect(ActorsToday([open, .watermark(notRead)]).appsSummary?.onlineNow.value == .unknown(.notReported))
        #expect(ActorsToday([open]).appsSummary?.onlineNow.value == .unknown(.notReported))
    }

    @Test func `nothing of a day is printed`() throws {
        let app = try Subjects.observed("do-not-print")
        let today = try ActorsToday([Flow.ended(app, Places.service("svc-a"), from: 0, to: 1)])
        var dumped = ""
        dump(today, to: &dumped)
        dump(today.actors, to: &dumped)
        #expect(!dumped.contains("do-not-print"))
        #expect(!"\(today) \(today.actors)".contains("do-not-print"))
    }
}
