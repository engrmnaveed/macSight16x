// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a day kept from read to read holds, and what it lets go. That it says what the day given whole does is
/// `ActorsLedgerPropertyTests`'.
struct ActorsLedgerTests {
    static func ledger(
        _ calls: [[BurstGrouper.Input]], dayStart: Double = 0, treatedAsBrowsers: Set<SessionID> = []
    ) -> ActorsLedger {
        var ledger = ActorsLedger(dayStart: Clock.at(dayStart))
        for call in calls {
            ledger.apply(call, treatedAsBrowsers: treatedAsBrowsers)
        }
        return ledger
    }

    static func today(_ ledger: ActorsLedger, at moment: Double) -> ActorsToday {
        ActorsToday(ledger, connections: AgentsReading.knowsAll, at: Clock.at(moment))
    }

    static func records(of subject: Subject, in ledger: ActorsLedger) -> [ConnectionActivity] {
        ledger.inputs(of: subject).compactMap(\.record)
    }

    // MARK: What a read costs

    /// A read adds up the connections still open and nothing else, however long the day is.
    @Test func `a connection that has ended is held in its actor's sum alone`() throws {
        let app = try Actors.app("app-a")
        let place = try Places.service("svc-a")
        var ledger = ActorsLedger(dayStart: Clock.start)
        for minute in 0 ..< 500 {
            let start = Double(minute * 60)
            let ended = Record(app, place).with { ($0.firstSeen, $0.end) = (start, start + 10) }
            try ledger.apply([ended.input, Marks.watermark(start + 59)], treatedAsBrowsers: [])
            #expect(ledger.openConnections == 0 && ledger.heldRecords == 0)
        }
        let one = Record(app, place).open(at: 30000)
        try ledger.apply([one.input], treatedAsBrowsers: [])
        #expect(ledger.openConnections == 1)
        #expect(Self.today(ledger, at: 30000).actor(app)?.connections.exact == 501)
    }

    @Test func `a connection that was over before the day is in no sum`() throws {
        let app = try Actors.app("app-a")
        let place = try Places.service("svc-a")
        let before = try Record(app, place).with { ($0.firstSeen, $0.end) = (10, 90) }.input
        let ledger = Self.ledger([[before, Marks.watermark(200)]], dayStart: 100)
        #expect(Self.today(ledger, at: 200).actors.isEmpty)
    }

    // MARK: The records of a session

    /// An open connection that a source looks at for hours says the same each time but for how late it was seen. How
    /// often the source looks is in each of its records.
    @Test(arguments: [nil, Duration.seconds(5)])
    func `of looks that say the same, the first and the last are held`(interval: Duration?) throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        var record = try Record(agent, Places.service("svc-a")).with {
            $0.interval = interval
            $0.coverage = Record.coverage(existence: interval == nil ? .exact : .sampled)
        }
        var ledger = ActorsLedger(dayStart: Clock.start)
        for time in stride(from: 10.0, through: 3600, by: 60) {
            try ledger.apply([record.open(at: time).input], treatedAsBrowsers: [])
        }
        #expect(Self.records(of: agent, in: ledger).map(\.lastSeen) == [10, 3550].map(Clock.at))
        // One that says something new stays: it says when.
        record.bytes = Record.carrying(900, 900)
        for time in [3610.0, 3670, 3730] {
            try ledger.apply([record.open(at: time).input], treatedAsBrowsers: [])
        }
        try ledger.apply([record.with { $0.end = 3750 }.input], treatedAsBrowsers: [])
        #expect(Self.records(of: agent, in: ledger).map(\.lastSeen) == [10, 3550, 3610, 3730, 3750].map(Clock.at))
    }

    /// Whose a connection is can be read later than that it is there.
    @Test func `a connection that becomes a session's is held from its first record`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let app = try Actors.app("app-a")
        let place = try Places.service("svc-a")
        let own = Record(app, place)
        let other = Record(app, place)
        var ledger = ActorsLedger(dayStart: Clock.start)
        for time in [10.0, 20, 30] {
            let inputs = try [own, other].map { record in
                try record.with { $0.bytes = Record.carrying(UInt64(time), 0) }.open(at: time).input
            }
            ledger.apply(inputs, treatedAsBrowsers: [])
        }
        #expect(ledger.heldRecords == 4, "of a connection of no session, the first and the last")
        try ledger.apply(
            [own.with { $0.subject = agent }.open(at: 40).input, other.with { $0.end = 40 }.input],
            treatedAsBrowsers: []
        )
        #expect(Self.records(of: agent, in: ledger).map(\.lastSeen) == [10, 30, 40].map(Clock.at))
        #expect(Self.records(of: agent, in: ledger).allSatisfy { $0.id == own.id })
        #expect(ledger.heldRecords == 3, "the other ended as no session's")
        #expect(Self.records(of: app, in: ledger).isEmpty)
    }

    /// What it carried in the day is what its count grew by since the day's first record of it, whoever's it was then.
    /// And a later record need not repeat where it went, or how a question about it ended.
    @Test func `what only an earlier record of such a connection says is held too`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let record = try Record(Actors.app("app-a"), Places.address(.ipv4(203, 0, 113, 7))).with { $0.firstSeen = -900 }
        func carried(_ bytes: UInt64, at time: Double) -> Record {
            record.with { $0.bytes = Record.carrying(bytes, 0) }.open(at: time)
        }
        let given = [
            carried(100, at: -600), carried(500, at: -60), carried(700, at: 60),
            carried(900, at: 120).with {
                $0.hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .keptStoppedByYou)
            },
            carried(950, at: 150),
            carried(1000, at: 180).with { ($0.remote, $0.firstContact, $0.hold) = (.unknown(.notReported), nil, nil) },
            carried(1200, at: 240).with { $0.subject = agent },
        ]
        var ledger = ActorsLedger(dayStart: Clock.start)
        for record in given {
            try ledger.apply([record.input], treatedAsBrowsers: [])
        }
        let held = Self.records(of: agent, in: ledger)
        // The one at 150 says nothing that the next does not.
        #expect(held.map(\.lastSeen) == [-600, -60, 60, 120, 180, 240].map(Clock.at))
        let life = LedgerScope.Life(start: .seenSince(Clock.start))
        var day = DestinationLedger(start: Clock.start, scope: LedgerScope(agent, life: life))
        day.apply(held.map { BurstGrouper.Input.connection($0) })
        let entry = try #require(day.day(at: Clock.at(240)).entries.first)
        #expect(entry.bytes.sent == LedgerAmount.atLeast(500))
    }

    @Test func `a connection that moves to another session is held of both, whole`() throws {
        let (first, second) = try (
            Actors.agent(ActorID(), session: SessionID()), Actors.agent(ActorID(), session: SessionID())
        )
        let record = try Record(first, Places.service("svc-a"))
        let ledger = try Self.ledger([
            [record.open(at: 10).input], [record.with { ($0.subject, $0.end) = (second, 20) }.input],
        ])
        for subject in [first, second] {
            #expect(Self.records(of: subject, in: ledger).map(\.subject) == [first, second])
        }
        #expect(Self.today(ledger, at: 20).actors.map(\.subject) == [second])
    }

    /// The last word on how far the day was read is not always the furthest.
    @Test func `with a session's records come every gap, every look, and how far the day was read`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let looks = try Marks.looks(10, 20)
        let gaps = try [Marks.gap(30, 40), Marks.gap(30, 40, stream: .processes)]
        let notRead = Watermark(
            connections: .unknown(.notCovered), processes: .unknown(.notCovered), now: Clock.at(60)
        )
        let ledger = try Self.ledger([
            [.lookedOnly(looks), Record(agent, Places.service("svc-a")).input], gaps + [Marks.watermark(50)],
            [.watermark(notRead)],
        ])
        let inputs = ledger.inputs(of: agent)
        #expect(inputs.count == 6)
        #expect(ledger.gaps.map(\.stream) == [.connections, .processes])
        var stretches: [LookedOnly] = []
        var marks: [Watermark] = []
        for input in inputs {
            switch input {
            case let .lookedOnly(stretch): stretches.append(stretch)
            case let .watermark(mark): marks.append(mark)
            case .connection, .gap: break
            }
        }
        #expect(stretches == [looks])
        #expect(marks == [Marks.watermark(at: 50), notRead])
        #expect(Self.today(ledger, at: 60).readThrough == .known(Clock.at(50)))
    }

    /// The processes were not looked at, and still are not: the source tells of the same gap again, longer.
    @Test func `a gap in the processes that grows is one gap`() throws {
        let ledger = try Self.ledger([
            [Marks.gap(30, 40, stream: .processes)], [Marks.gap(30, 90, stream: .processes)],
            [Marks.gap(100, 110, stream: .processes), Marks.gap(30, 35)],
        ])
        #expect(ledger.gaps.map(\.to) == [90, 110, 35].map(Clock.at))
        #expect(Self.today(ledger, at: 120).processGapEnds == Set([90, 110].map(Clock.at)))
    }

    /// Quiet is counted from the end of the latest gap, so of two tellings of one gap the one that ends sooner would
    /// have an agent idle for a time in which nobody looked.
    @Test func `a gap in the processes that is told shorter keeps the later end`() throws {
        let ledger = try Self.ledger([
            [Marks.gap(30, 90, stream: .processes)], [Marks.gap(30, 40, stream: .processes)],
            // Of another reason, or in the connections, it is another gap.
            [Marks.gap(30, 50, .switchedOff, stream: .processes), Marks.gap(30, 35)],
        ])
        #expect(ledger.gaps.map(\.to) == [90, 50, 35].map(Clock.at))
        #expect(Self.today(ledger, at: 120).latestGapEnd == Clock.at(90))
    }

    /// One seen before the last gap began may have closed in it, so it is not said to be open.
    @Test(arguments: [(20.0, false), (45, true)])
    func `a gap that is told of late is not the latest for it`(_ lastSeen: Double, _ isOnline: Bool) throws {
        let app = try Actors.app("app-a")
        let ledger = try Self.ledger([
            [Record(app, Places.service("svc-a")).open(at: lastSeen).input, Marks.gap(30, 40)],
            [Marks.gap(12, 15), Marks.watermark(50)],
        ])
        #expect(Self.today(ledger, at: 50).actor(app)?.isOnlineNow == isOnline)
    }

    // MARK: Browsers

    /// A session can be known to be a browser's only after its connections were told of with their places. The ledger
    /// that was kept is then the one that was never given a place of it, in everything it holds: so in the sum of what
    /// has ended, in what is open, and in the records. Other sessions and apps keep theirs.
    @Test func `a ledger kept while a session turns out to be a browser's holds no place of it`() throws {
        let session = SessionID()
        let agent = try Actors.agent(ActorID(), session: session)
        let other = try Actors.agent(agent.id, session: SessionID())
        let app = try Actors.app("app-a")
        // One of its connections came under another number of its agent's.
        let again = try Actors.agent(ActorID(), session: session)
        let new = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        let (service, address) = try (Places.service("svc-a"), Places.address(.ipv4(203, 0, 113, 7)))
        func ended(_ who: Subject, _ place: Destination) -> Record {
            Record(who, place).with { ($0.end, $0.firstContact) = (20, new) }
        }
        let open = Record(agent, service).with { $0.firstContact = new }
        // Of another session and of an app at first: where they went is this session's place too.
        let moved = [Record(other, address), Record(app, address)]
        let given = try [
            [ended(agent, service), ended(agent, address), ended(again, address), ended(other, service)]
                + [ended(app, address)] + ([open] + moved).map { $0.open(at: 20) },
            [open.with { $0.destination = address }.open(at: 40)]
                + moved.map { $0.with { $0.subject = agent }.open(at: 40) },
        ].map { try $0.map { try $0.input } }
        var kept = Self.ledger(given)
        var known = Self.ledger(given, treatedAsBrowsers: [session])
        #expect(kept != known && Self.records(of: agent, in: kept).contains { $0.destination != .notKept })

        kept.apply([Marks.watermark(60)], treatedAsBrowsers: [session])
        known.apply([Marks.watermark(60)], treatedAsBrowsers: [])
        #expect(kept == known)
        #expect(kept.isTreatedAsBrowser(agent) && !kept.isTreatedAsBrowser(other))
        let own = Self.records(of: agent, in: kept)
        #expect(own.count == 8 && own.allSatisfy { $0.destination == .notKept && $0.remote == .unknown(.notReported) })
        let totals = try #require(Self.today(kept, at: 60).actor(agent)?.totals)
        #expect(totals.connections?.exact == 5 && totals.services.said == nil && totals.newServices.said == nil)
        #expect(Self.today(kept, at: 60).actor(other)?.totals.services.exact == 1)
        #expect(Self.records(of: other, in: kept).filter { $0.destination == service }.count == 1)

        // What comes after it is held as it would have been too.
        let later = try [open.with { $0.end = 80 }.input, Record(agent, service).open(at: 80).input]
        kept.apply(later, treatedAsBrowsers: [])
        known.apply(later, treatedAsBrowsers: [])
        #expect(kept == known)
    }

    /// A session stays a browser's for as long as its day does, also in an answer that says nothing of it.
    @Test func `a browser's session said once keeps no place from then on`() throws {
        let session = SessionID()
        let agent = try Actors.agent(ActorID(), session: session)
        var ledger = try Self.ledger([[Record(agent, Places.service("svc-a")).input]], treatedAsBrowsers: [session])
        let next = try Record(agent, Places.service("svc-b"))
        try ledger.apply([next.input, Marks.watermark(30)], treatedAsBrowsers: [])
        #expect(Self.records(of: agent, in: ledger).count == 2)
        #expect(Self.records(of: agent, in: ledger).allSatisfy { $0.destination == .notKept })
        let totals = try #require(Self.today(ledger, at: 30).actor(agent)?.totals)
        #expect(totals.connections?.exact == 2 && totals.services.said == nil)
    }

    /// So can an app: a source then tells of its open connection again, with nothing of where it went.
    @Test func `of an open connection found late to be a browser's no earlier record says where it went`() throws {
        let record = try Record(Actors.app("app-a"), Places.service("svc-a"))
        let named = try [10.0, 20, 30].map { try record.open(at: $0).input }
        let late = try record.with { $0.destination = .ofBrowser }.open(at: 40).input
        let kept = Self.ledger([named, [late]])
        #expect(kept == Self.ledger([named.map(\.placeNotKept), [late]]) && kept.heldRecords > 1)
    }

    @Test func `nothing of a day is printed`() throws {
        let app = try Actors.app("do-not-print")
        let ledger = try Self.ledger([[Record(app, Places.service("svc-a")).input]])
        var dumped = ""
        dump(ledger, to: &dumped)
        #expect(!dumped.contains("do-not-print") && !"\(ledger)".contains("do-not-print"))
    }
}
