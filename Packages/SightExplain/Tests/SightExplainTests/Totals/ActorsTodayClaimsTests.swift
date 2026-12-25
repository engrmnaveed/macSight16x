// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a figure of the day claims (the lead's rulings on the feed's review): exact only where nothing it counts could
/// have been missed, a service only where a place has a name, and nothing of a place that is not kept.
struct ActorsTodayClaimsTests {
    static let context = AgentsWords.context

    /// A connection that ended, with what its provider knows changed by the test.
    static func seen(
        _ subject: Subject,
        _ destination: Destination,
        at second: Double,
        _ change: (inout ConnectionCoverage) -> Void
    ) throws -> BurstGrouper.Input {
        var coverage = ConnectionActivityTests.exactCoverage
        change(&coverage)
        return try .connection(ConnectionActivity(
            id: ConnectionID(), subject: subject, tool: .subjectItself, destination: destination,
            remote: Flow.remote(of: destination), direction: .known(.outbound),
            bytes: .known(ByteCounts(sent: 100, received: 200)),
            firstSeen: Clock.at(second), firstSeenIsStart: true, lastSeen: Clock.at(second),
            end: ConnectionEnd(time: Clock.at(second), isExact: true),
            firstContact: Flow.firstContact(with: destination), verdict: nil, reason: nil, hold: nil,
            coverage: coverage, interval: nil
        ))
    }

    /// Whether each figure of an actor is exact: its connections, its services, its new ones, and what it sent.
    static func exact(_ actor: ActorToday?) throws -> [Bool] {
        let actor = try #require(actor)
        return [
            actor.connections.exact != nil, actor.totals.services.exact != nil,
            actor.totals.newServices.exact != nil, actor.totals.sent.exact != nil,
        ]
    }

    // MARK: How well a connection was seen

    /// That a connection was the actor's is as much a part of its figures as that it happened.
    @Test func `with whose a connection was only sampled, no figure that counts it is exact`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        for change in [\ConnectionCoverage.process, \.existence] {
            let input = try Self.seen(app, place, at: 1) { $0[keyPath: change] = .sampled }
            let today = try ActorsToday([Flow.ended(app, place, from: 0, to: 0), input, Marks.watermark(9)])
            #expect(try Self.exact(today.actor(app)) == [false, false, false, false])
            #expect(today.actor(app)?.connections.value == .known(2))
            #expect(today.appsSummary?.apps.exact == nil && today.appsSummary?.apps.value == .known(1))
        }
    }

    @Test func `with bytes only sampled, what was sent is a lower bound and the counts are exact`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let sampled = try Self.seen(app, place, at: 1) { $0.bytes = .sampled }
        let today = try ActorsToday([Flow.ended(app, place, from: 0, to: 0), sampled])
        #expect(try Self.exact(today.actor(app)) == [true, true, true, false])
        #expect(today.actor(app)?.totals.sent.value == .known(200))
    }

    /// The rule itself is the ledger's, and so is its table (`DestinationLedgerAmountTests`); these are its words here.
    /// The connection sent 900, and 400 of them by the day's first record of it.
    @Test func `what was sent is said as sent today, and at least where a start or an end was not seen`() throws {
        let app = try Subjects.observed("app-a")
        let whole = try Record(app, Places.service("svc-a")).with { $0.bytes = Record.carrying(900, 0) }
        let sinceMidnight = whole.with { $0.firstSeen = -50 }
        let openAt = { (time: Double) in sinceMidnight.open(at: time).with { $0.bytes = Record.carrying(400, 0) } }
        for (records, words) in [
            ([whole], "1 service · sent 900 bytes"),
            ([whole.with { $0.firstSeenIsStart = false }], "1 service · sent at least 900 bytes"),
            ([whole.with { $0.endIsExact = false }], "1 service · sent at least 900 bytes"),
            ([openAt(0), sinceMidnight], "1 service · sent 500 bytes"),
            ([openAt(5), sinceMidnight], "1 service · sent at least 500 bytes"),
            ([sinceMidnight], "1 service"),
        ] {
            let actor = try #require(ActorsToday(records.map { try $0.input }).actor(app))
            #expect(Sentence.appDetail(actor, context: Self.context).text == words)
        }
    }

    // MARK: Time Sight was not observing

    /// The day's rows span the whole day, so a gap in it leaves each of their totals a lower bound.
    @Test(arguments: Marks.reasons)
    func `a gap in the day makes the day's totals lower bounds, for every reason there is and for none known`(
        reason: Observed<GapReason>
    ) throws {
        let app = try Subjects.observed("app-a")
        let system = try Subjects.system()
        let place = try Places.service("svc-a")
        let connections = try [
            Flow.ended(app, place, from: 0, to: 1), Flow.ended(system, place, from: 0, to: 1),
            Flow.ended(app, Places.service("svc-b"), from: 5010, to: 5011),
        ]
        let whole = ActorsToday(connections + [Marks.watermark(5020)])
        #expect(try Self.exact(whole.actor(app)) == [true, true, true, true])
        let broken = try ActorsToday(connections + [Marks.gap(10, 5000, because: reason), Marks.watermark(5020)])
        #expect(try Self.exact(broken.actor(app)) == [false, false, false, false])
        #expect(broken.macOS?.services.value == .known(1) && broken.macOS?.services.exact == nil)
        let apps = try #require(broken.appsSummary)
        #expect(Sentence.appsTitle(apps, context: Self.context).text == "Apps (at least 1)")
        #expect(Sentence.appsTotals(apps, context: Self.context)?.text
            == "0 online now · at least 2 services · sent at least 200 bytes")
    }

    /// What was missed earlier in the day does not touch how many are online at this moment.
    @Test func `how many apps are online now is exact after a gap`() throws {
        let app = try Subjects.observed("app-a")
        let open = try BurstGrouper.Input.connection(Flow.record(
            subject: app, destination: Places.service("svc-a"), firstSeen: 60
        ))
        let today = try ActorsToday([Marks.gap(10, 50), open, Marks.watermark(70)])
        #expect(today.appsSummary?.onlineNow.exact == 1 && today.appsSummary?.apps.exact == nil)
    }

    @Test func `a gap in the process stream alone hides no connection`() throws {
        let app = try Subjects.observed("app-a")
        let today = try ActorsToday([
            Flow.ended(app, Places.service("svc-a"), from: 0, to: 1), Marks.gap(10, 50, stream: .processes),
        ])
        #expect(try Self.exact(today.actor(app)) == [true, true, true, true])
        #expect(today.latestGapEnd == Clock.at(50) && !today.mayHaveMissed)
    }

    /// Each total by its own time: a session's is the part of the day it has run for. What makes one a lower bound is
    /// `CoveredTimeTests`'; these are its words.
    @Test func `a session begun after the gap is told exactly, and one that ran through it with at least`() throws {
        let agent = try Subjects.registered("Codex")
        let today = try ActorsToday([
            Marks.gap(100, 200), Flow.ended(agent, Places.service("svc-a"), from: 300, to: 301),
        ])
        for (start, words) in [
            (200.0, "1 service · sent 100 bytes"), (0, "At least 1 service · sent at least 100 bytes"),
        ] {
            let life = LedgerScope.Life(start: .began(Clock.at(start)))
            let totals = try #require(today.totals(of: agent, during: life))
            #expect(Sentence.serviceTotals(totals, context: Self.context)?.text == words)
            #expect(try today.totals(of: Subjects.registered("Codex"), during: life) == nil)
        }
    }

    // MARK: Addresses with no name

    /// Three addresses may be one service: they are counted as addresses, and never "at least 3 services".
    @Test func `addresses with no name are counted apart from the services`() throws {
        let app = try Subjects.observed("app-a")
        let addresses = try (1 ... 3).map { last in
            try SampleDay.record(
                app, Places.address(.ipv4(203, 0, 113, UInt8(last)), .notCovered), bytes: .unknown(.notCovered),
                from: Clock.at(Double(last)), seen: Clock.at(Double(last)), sampled: true
            )
        }
        let alone = try #require(ActorsToday(addresses).actor(app))
        #expect(alone.totals.services.value == .known(0) && alone.totals.addresses.value == .known(3))
        #expect(Sentence.appDetail(alone, context: Self.context).text == "At least 3 addresses")
        let services = try ["svc-a", "svc-b"].map { try Flow.ended(app, Places.service($0), from: 9, to: 9) }
        let both = try #require(ActorsToday(addresses + services).actor(app))
        #expect(Sentence.appDetail(both, context: Self.context).text
            == "At least 2 services and at least 3 addresses · sent at least 200 bytes")
    }

    @Test func `one address is one, whatever the reason it has no name, in one app and over all`() throws {
        let address = InternetAddress.ipv4(203, 0, 113, 1)
        let apps = try [Subjects.observed("app-a"), Subjects.observed("app-b")]
        let inputs = try apps.enumerated().flatMap { index, app in
            try [
                Flow.ended(app, Places.address(address, .notReported), from: Double(index), to: Double(index)),
                Flow.ended(app, Places.address(address, .notCovered, claim: "api.a.example"), from: 5, to: 5),
            ]
        }
        let today = ActorsToday(inputs + [Marks.watermark(9)])
        for app in apps {
            #expect(today.actor(app)?.totals.addresses.exact == 1 && today.actor(app)?.totals.services.exact == 0)
        }
        let row = try #require(today.appsSummary)
        #expect(row.totals.addresses.exact == 1 && row.totals.services.exact == 0)
        #expect(Sentence.appsTotals(row, context: Self.context)?.text
            == "0 online now · 1 address · sent 400 bytes")
    }

    /// Two programs can each have sent an amount that is known to the byte, and both together more than a figure holds.
    @Test func `a sum past the most a figure can hold is a lower bound`() throws {
        let place = try Places.service("svc-a")
        for (more, isExact) in [(UInt64(0), true), (1, false)] {
            let today = try ActorsToday([
                Record(Subjects.observed("app-a"), place).with { $0.bytes = Record.carrying(.max, 0) }.input,
                Record(Subjects.observed("app-b"), place).with { $0.bytes = Record.carrying(more, 0) }.input,
                Marks.watermark(30),
            ])
            #expect(today.appsRow.allSatisfy { $0.totals.sent.exact != nil })
            let sent = try #require(today.appsSummary?.totals.sent)
            #expect(sent.value == .known(.max) && (sent.exact != nil) == isExact)
        }
    }

    // MARK: Places not kept

    /// Decision 98: how many services there were is not known, so macOS is told by its connections, and no two counts
    /// on the page differ by the places that are not kept.
    @Test func `macOS with a place not kept is told by its connections and by no service`() throws {
        let system = try Subjects.system()
        let kept = try [
            Flow.ended(system, Places.service("svc-a"), from: 0, to: 1),
            Flow.ended(system, Places.service("svc-b"), from: 0, to: 1),
            Flow.ended(system, Places.address(.ipv4(203, 0, 113, 1)), from: 0, to: 1),
        ]
        let whole = try #require(ActorsToday(kept).macOS)
        #expect(whole.connections == nil)
        #expect(Sentence.macOSTotals(whole, context: Self.context)?.text
            == "2 services and 1 address · sent 300 bytes")
        let part = try #require(ActorsToday(kept + [Flow.ended(system, .notKept, from: 0, to: 1)]).macOS)
        #expect(part.connections?.exact == 4)
        for figure in [part.services, part.newServices, part.addresses] {
            #expect(figure.value == .unknown(.notCovered))
        }
        #expect(Sentence.macOSTotals(part, context: Self.context)?.text == "4 connections · sent 400 bytes")
    }

    /// The lead's ruling on the session's page: a session with a place not kept says how many services it reached at
    /// least, as its page does. What it sent is all counted, so it is said as it is. With no place kept there is no
    /// count of services to say, not even a least one, and its connections stand in their place.
    @Test func `a session with a place not kept says its services with "at least"`() throws {
        let agent = try Subjects.registered("Claude Code")
        let life = LedgerScope.Life(start: .began(Clock.at(0)))
        let kept = try [
            Flow.ended(agent, Places.service("svc-a"), from: 0, to: 1),
            Flow.ended(agent, Places.service("svc-b"), from: 0, to: 1),
            Flow.ended(agent, Places.address(.ipv4(203, 0, 113, 1)), from: 0, to: 1),
        ]
        let lost = try [Flow.ended(agent, .notKept, from: 0, to: 1), Flow.ended(agent, .notKept, from: 2, to: 3)]
        func line(_ inputs: [BurstGrouper.Input]) throws -> String? {
            let today = ActorsToday(inputs)
            let totals = try #require(today.totals(of: agent, during: life))
            #expect(today.actor(agent)?.totals == totals)
            return Sentence.serviceTotals(totals, context: Self.context)?.text
        }
        #expect(try line(kept) == "2 services and 1 address · sent 300 bytes")
        #expect(try line(kept + lost) == "At least 2 services and at least 1 address · sent 500 bytes")
        #expect(try line(lost) == "2 connections · sent 200 bytes")
    }

    /// The line about browsers says why a browser's places are not among the services. Nothing says it of another app
    /// with a place that is not kept, nor of any program of another account, which is never called a browser: the count
    /// of services is then the least there may have been.
    @Test func `the Apps row counts services at least where an app that is no browser has a place not kept`() throws {
        let app = try Subjects.observed("app-a")
        let other = try Subjects.observed("app-b")
        let another = try Subject(
            id: other.id, session: nil, kind: .app, name: other.name, basis: other.basis, account: .another
        )
        func services(_ destination: Destination, of subject: Subject) throws -> Figure<Int>? {
            try ActorsToday([
                Flow.ended(app, Places.service("svc-a"), from: 0, to: 1),
                Flow.ended(subject, destination, from: 0, to: 1),
            ]).appsSummary?.totals.services
        }
        #expect(try services(.ofBrowser, of: other)?.exact == 1)
        for (destination, subject) in [
            (Destination.notKept, other), (.notKept, another), (.ofBrowser, another),
        ] {
            let least = try #require(try services(destination, of: subject))
            #expect(least.exact == nil && least.value == .known(1))
        }
    }

    // MARK: Another account

    /// `../decisions.md` #62 a: another account's system program is another account's, and not the person's macOS.
    @Test func `another account's system program is not in the macOS row`() throws {
        let system = try Subjects.system()
        let other = try Subject(
            id: system.id, session: nil, kind: .system, name: system.name, basis: system.basis, account: .another
        )
        // Another account's connection never names a site: it is an address alone.
        let place = try Places.address(.ipv4(203, 0, 113, 1))
        let both = try ActorsToday([
            Flow.ended(system, place, from: 0, to: 1), Flow.ended(other, place, from: 2, to: 3),
        ])
        #expect(both.macOS?.sent.exact == 100)
        #expect(both.otherAccounts.map(\.subject) == [other])
        #expect(try ActorsToday([Flow.ended(other, place, from: 2, to: 3)]).macOS == nil)
    }
}
