// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What each slice of a session's time carried: where data stands, and where it is not known. The session is Claude
/// Code's, of 50 minutes unless a test says otherwise, so a slice is a minute.
struct SessionTrafficTests {
    static let length = 3000.0

    /// The traffic of records and other inputs, read up to the moment it is asked for unless `read` says less. What the
    /// day can know is what its connections show, and what `sources` can.
    static func traffic(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        dayStart: Double = 0,
        at moment: Double = length,
        read: Double? = nil,
        sources: ConnectionCoverage? = nil
    ) throws -> SessionTraffic {
        let inputs = try records.map { try $0.input } + others + [Marks.watermark(read ?? moment)]
        let life = LedgerScope.Life(start: start)
        let scope = try LedgerScope(Sessions.claudeCode(), life: life)
        let day = Ledgers.day(inputs, start: dayStart, scope: scope, at: moment)
        return SessionTraffic(
            inputs, of: day, knowing: DayKnowledge(day, sources: sources, decide: false)
        )
    }

    /// The slices that are not exactly nothing, by their number.
    static func notable(_ traffic: SessionTraffic) -> [Int: SessionTraffic.Amount] {
        Dictionary(uniqueKeysWithValues: traffic.slices.enumerated().compactMap { place, slice in
            slice.amount == .exact(0) ? nil : (place, slice.amount)
        })
    }

    /// The slices of one connection's records, in order.
    static func notable(_ records: [Record], and others: [BurstGrouper.Input] = []) throws -> [
        Int: SessionTraffic.Amount
    ] {
        try notable(traffic(records, and: others))
    }

    /// One connection of the session, opened at a moment, that has carried these bytes each time it was read.
    static func counted(_ readings: [(at: Double, sent: UInt64)], ends: Bool = true, from: Double = 0) throws
        -> [Record]
    {
        let record = try Sessions.record(Places.host("api.b.example"))
        return readings.enumerated().map { place, reading in
            let isLast = place == readings.count - 1
            return record.with {
                $0.firstSeen = from
                $0.bytes = Record.carrying(reading.sent, 0)
                $0.end = isLast && ends ? reading.at : nil
                $0.lastSeen = reading.at
            }
        }
    }

    // MARK: Where data stands

    @Test func `data stands in the slice in which it was counted, both ways together`() throws {
        let one = try Sessions.record(Places.host("api.b.example"), sent: 8, received: 40).with {
            $0.firstSeen = 70
            $0.end = 100
        }
        let other = try Sessions.service("GitHub", received: 2).with {
            $0.firstSeen = 110
            $0.end = 115
        }
        let traffic = try Self.traffic([one, other])
        #expect(traffic.measure == .data && traffic.slices.count == 50)
        #expect(Self.notable(traffic) == [1: .exact(150)])
        #expect(traffic.slices[1].start == Clock.at(60) && traffic.slices[1].end == Clock.at(120))
    }

    @Test func `each count gives what moved since the one before it`() throws {
        let records = try Self.counted([(0, 0), (30, 10), (80, 10), (130, 70), (180, 75)])
        #expect(try Self.notable(records) == [0: .exact(10), 2: .exact(65)])
        #expect(try Self.notable(records.reversed()) == [0: .exact(10), 2: .exact(65)])
    }

    /// Ruling Q2: how much moved in each of the minutes is not known, and it is not spread over them. The slice of the
    /// first count is among them.
    @Test func `what moved between two counts further apart than a slice is in none, and each is not known`() throws {
        let records = try Self.counted([(30, 0), (200, 90), (230, 95)])
        #expect(try Self.notable(records) == [
            0: .notKnown, 1: .notKnown, 2: .notKnown, 3: .atLeast(5),
        ])
        // Where nothing moved between them there is nothing to doubt.
        #expect(try Self.notable(Self.counted([(30, 0), (2000, 0)])).isEmpty)
    }

    /// The other connections of those minutes are still known.
    @Test func `a slice with something known and something not is at least what is known`() throws {
        let long = try Self.counted([(30, 0), (200, 90)])
        let short = try Self.counted([(70, 0), (75, 6)], from: 70)
        #expect(try Self.notable(long + short) == [
            0: .notKnown, 1: .atLeast(6), 2: .notKnown, 3: .notKnown,
        ])
    }

    /// Which count was wrong is not known, so neither is anything placed by them.
    @Test func `a count that goes back leaves nothing of its connection known`() throws {
        let records = try Self.counted([(10, 5), (70, 90), (100, 40), (130, 50)])
        #expect(try Self.notable(records) == [0: .notKnown, 1: .notKnown, 2: .notKnown])
    }

    // MARK: No count, or not the whole of it

    @Test func `a connection with no count leaves the slices it was open in not known`() throws {
        let blind = try Self.counted([(200, 0)], from: 70).map { record in
            record.with { $0.bytes = .unknown(.notReported) }
        }
        #expect(try Self.notable(blind) == [1: .notKnown, 2: .notKnown, 3: .notKnown])
        let open = blind.map { $0.open(at: 200) }
        #expect(try Self.notable(open).count == 49, "one still open may be carrying more")
        // Counted once, and then no more.
        let lost = try Self.counted([(20, 7), (200, 0)]).enumerated().map { place, record in
            place == 0 ? record : record.with { $0.bytes = .unknown(.notReported) }
        }
        #expect(try Self.notable(lost) == [0: .atLeast(7), 1: .notKnown, 2: .notKnown, 3: .notKnown])
        // A record without a count between two that have one leaves out nothing.
        let between = try Self.counted([(20, 7), (40, 0), (55, 9)]).enumerated().map { place, record in
            place == 1 ? record.with { $0.bytes = .unknown(.notReported) } : record
        }
        #expect(try Self.notable(between) == [0: .exact(9)])
    }

    @Test func `a count that is worked out is none, and one read at looks is the least there was`() throws {
        let workedOut = try Self.counted([(20, 7)]).map { record in
            record.with { $0.coverage = Record.coverage(bytes: .inferred) }
        }
        #expect(try Self.notable(workedOut) == [0: .notKnown])
        let looked = try Self.counted([(20, 7), (70, 9)]).map { record in
            record.with { $0.coverage = Record.coverage(bytes: .sampled) }
        }
        #expect(try Self.notable(looked) == [0: .atLeast(7), 1: .atLeast(2)])
    }

    @Test func `what a connection had carried when it was first seen is not placed`() throws {
        let late = try Self.counted([(70, 100), (100, 130)], from: 70).map { record in
            record.with { $0.firstSeenIsStart = false }
        }
        #expect(try Self.notable(late) == [1: .atLeast(30)])
    }

    @Test func `a connection only found gone may have carried more until then`() throws {
        let gone = try Self.counted([(20, 7), (200, 7)]).enumerated().map { place, record in
            place == 0 ? record : record.with {
                $0.endIsExact = false
                $0.lastSeen = 50
            }
        }
        #expect(try Self.notable(gone) == [0: .atLeast(7), 1: .notKnown, 2: .notKnown, 3: .notKnown])
    }

    // MARK: A day that began in the middle

    /// The day, and so the page of a session older than it, begins at 0; the connection was opened before.
    @Test func `of a connection open as the day began, only what it carried since is placed`() throws {
        let since = AgentRun.Start.began(Clock.at(-500))
        let known = try Self.counted([(-20, 50), (0, 50), (30, 80)], from: -100)
        #expect(try Self.notable(Self.traffic(known, start: since)) == [0: .exact(30)])
        // What it had carried as the day began lies between two counts.
        let between = try Self.counted([(-20, 50), (70, 60), (100, 80)], from: -100)
        #expect(try Self.notable(Self.traffic(between, start: since)) == [0: .notKnown, 1: .atLeast(20)])
        // Not read since the day began.
        let quiet = try Self.counted([(-20, 50)], ends: false, from: -100)
        #expect(try Self.notable(Self.traffic(quiet, start: since)).count == 50)
        // Over before it.
        let over = try Self.counted([(-20, 50)], from: -100)
        #expect(try Self.notable(Self.traffic(over, start: since)).isEmpty)
    }

    // MARK: What was missed or not read

    @Test func `a slice with a gap in it is never whole`() throws {
        let records = try Self.counted([(70, 0), (75, 6)], from: 70)
        let gap = try Marks.gap(100, 200, .notRunning)
        #expect(try Self.notable(records, and: [gap]) == [1: .atLeast(6), 2: .notKnown, 3: .notKnown])
        let processes = try Marks.gap(100, 200, .notRunning, stream: .processes)
        #expect(try Self.notable(records, and: [processes]) == [1: .exact(6)])
    }

    /// A gap whose reason is not known may always have hidden something.
    @Test(arguments: Marks.reasons) func `a gap leaves its slices short by its reason, also where none is known`(
        reason: Observed<GapReason>
    ) throws {
        let records = try Self.counted([(70, 0), (75, 6)], from: 70)
        let slices = try Self.notable(records, and: [Marks.gap(100, 200, because: reason)])
        #expect(slices == (Marks.mayHaveMissed(reason) ? [1: .atLeast(6), 2: .notKnown, 3: .notKnown] : [1: .exact(6)]))
    }

    /// The lead's rule: the lane does not run on to now as an empty line where nothing was read.
    @Test func `what was not read up to now is not known, and never empty`() throws {
        let records = try Self.counted([(70, 0), (75, 6)], from: 70)
        let behind = try Self.notable(Self.traffic(records, read: 2800))
        #expect(behind == [1: .exact(6), 46: .notKnown, 47: .notKnown, 48: .notKnown, 49: .notKnown])
        // Two minutes less is what a page is in the ordinary course.
        #expect(try Self.notable(Self.traffic(records, read: 2880)) == [1: .exact(6)])
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: .began(Clock.at(0))))
        let never = SessionTraffic([], of: Ledgers.day([], scope: scope, at: Self.length), knowing: .everything)
        #expect(never.slices.allSatisfy { $0.amount == .notKnown })
    }

    /// The bot's night: a stretch seen only at looks, then one in which everything is told of and counted.
    @Test func `in a stretch seen only at looks no slice is whole, and the others are`() throws {
        let records = try Self.counted([(70, 0), (75, 6)], from: 70) + Self.counted([(700, 0), (710, 9)], from: 700)
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(50, 130))
        #expect(try Self.notable(records, and: [looks]) == [
            0: .notKnown, 1: .atLeast(6), 2: .notKnown, 11: .exact(9),
        ])
        // A connection told of at looks proves the stretch, though none was given and it is another app's.
        let other = try Record(Actors.app("app-a"), Places.service("svc")).with {
            $0.firstSeen = 610
            $0.end = 620
            $0.coverage = Record.coverage(existence: .sampled)
        }
        #expect(try Self.notable(records + [other]) == [1: .exact(6), 10: .notKnown, 11: .exact(9)])
    }

    @Test func `only the session's connections are in it, as the latest record has them`() throws {
        let app = try Actors.app("app-a")
        let given = try Self.counted([(70, 0), (75, 6)], from: 70)
        let taken = [given[0], given[1].with { $0.subject = app }]
        let found = [given[0].with { $0.subject = app }, given[1]]
        #expect(try Self.notable(taken).isEmpty)
        #expect(try Self.notable(found) == [1: .exact(6)])
    }

    /// The counts of that time may not all be held any more (`ActorsLedger.inputs(of:)`), so none of them moves a byte
    /// from one slice to another.
    @Test func `what a connection carried while it was an app's is one step, up to the session's first count`() throws {
        let app = try Actors.app("app-a")
        func given(_ readings: [(at: Double, sent: UInt64)], toTheApp count: Int, from: Double = 0) throws -> [Record] {
            try Self.counted(readings, from: from).enumerated().map { place, record in
                place < count ? record.with { $0.subject = app } : record
            }
        }
        // No longer than a slice: it is placed at the session's first count.
        #expect(try Self.notable(given([(20, 10), (50, 40), (80, 45)], toTheApp: 1)) == [0: .exact(40), 1: .exact(5)])
        #expect(try Self.notable(given([(20, 10), (50, 40), (130, 45), (140, 50)], toTheApp: 2)) == [
            0: .notKnown, 1: .notKnown, 2: .atLeast(5),
        ])
        // Of one open as the day began, what it had carried by then is not known to the moment.
        let since = AgentRun.Start.began(Clock.at(-500))
        let grown = try given([(-20, 50), (10, 60), (30, 80), (70, 90)], toTheApp: 2, from: -100)
        #expect(try Self.notable(Self.traffic(grown, start: since)) == [0: .notKnown, 1: .exact(10)])
        let still = try given([(-20, 50), (10, 50), (30, 50), (40, 70)], toTheApp: 2, from: -100)
        #expect(try Self.notable(Self.traffic(still, start: since)) == [0: .exact(20)])
        // Its total is counted from the app's first count of the day, and says nothing where a later one is less.
        let less = try given([(-20, 50), (10, 90), (30, 80), (70, 85)], toTheApp: 2, from: -100)
        #expect(try Self.notable(Self.traffic(less, start: since)) == [0: .notKnown, 1: .notKnown])
    }
}

/// The same for a session whose source gives addresses and counts no data (the sampling provider's own coverage).
struct SessionTrafficSampledTests {
    /// A connection to an address, seen at looks from one moment to another, open still unless it was found gone.
    static func seen(_ from: Double, _ to: Double, gone: Double? = nil, _ address: UInt8 = 9) throws -> Record {
        try Record(Sessions.claudeCode(), LedgerWords.address(address, .notCovered)).with {
            $0.firstSeen = from
            $0.firstSeenIsStart = false
            $0.lastSeen = to
            $0.end = gone
            $0.endIsExact = false
            $0.bytes = .unknown(.notCovered)
            $0.coverage = ProviderCapabilities.sampling.coverage
            $0.interval = ProviderCapabilities.sampling.interval
        }
    }

    /// Looks that go on.
    static func looking() throws -> [BurstGrouper.Input] {
        try [.lookedOnly(Marks.looks(0, nil))]
    }

    @Test func `each slice says how many connections were seen in it`() throws {
        let records = try [
            Self.seen(10, 10, gone: 15), Self.seen(20, 130, gone: 135), Self.seen(70, 75, gone: 80),
            Self.seen(2990, 3000),
        ]
        let traffic = try SessionTrafficTests.traffic(records, and: Self.looking())
        #expect(traffic.measure == .connections)
        #expect(SessionTrafficTests.notable(traffic) == [
            0: .exact(2), 1: .exact(2), 2: .exact(1), 49: .exact(1),
        ])
    }

    /// A look proves a connection for its own moment. Only a source that tells of every end says that it is open since.
    @Test func `one still open counts until its last sighting, or until now where an end would be told`() throws {
        let seen = try Self.seen(2700, 2710)
        let looked = try SessionTrafficTests.traffic([seen], and: Self.looking())
        #expect(SessionTrafficTests.notable(looked) == [45: .exact(1)])
        let told = seen.with { $0.coverage = Record.coverage(existence: .exact, bytes: .unavailable) }
        #expect(try SessionTrafficTests.notable(SessionTrafficTests.traffic([told])) == [
            45: .exact(1), 46: .exact(1), 47: .exact(1), 48: .exact(1), 49: .exact(1),
        ])
    }

    /// Sight looked and saw none there, which is not the same as not having looked.
    @Test func `a slice Sight looked in and saw nothing in is none, and one it did not look in is not known`() throws {
        let records = try [Self.seen(10, 15, gone: 20), Self.seen(250, 255, gone: 260)]
        let gap = try Marks.gap(100, 270, .notRunning)
        let traffic = try SessionTrafficTests.traffic(records, and: Self.looking() + [gap], read: 2800)
        #expect(traffic.slices[3].amount == .notKnown)
        #expect(SessionTrafficTests.notable(traffic) == [
            0: .exact(1), 1: .notKnown, 2: .notKnown, 3: .notKnown, 4: .atLeast(1),
            46: .notKnown, 47: .notKnown, 48: .notKnown, 49: .notKnown,
        ])
    }

    @Test func `with no connection yet, the day's sources say what is counted`() throws {
        let sampling = ProviderCapabilities.sampling.coverage
        let traffic = try SessionTrafficTests.traffic([], and: Self.looking(), sources: sampling)
        #expect(traffic.measure == .connections && SessionTrafficTests.notable(traffic).isEmpty)
        let told = try SessionTrafficTests.traffic([], sources: Record.coverage())
        #expect(told.measure == .data && SessionTrafficTests.notable(told).isEmpty)
        // The night's looks are over, and what tells of connections now counts them.
        let night = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 60))
        let over = try SessionTrafficTests.traffic([], and: [night], sources: Record.coverage())
        #expect(over.measure == .data && SessionTrafficTests.notable(over) == [0: .notKnown])
    }

    /// A day of both: data is drawn, and where only looks were taken it is not known, whatever was seen. It is so
    /// before the first counted connection too, so that the lane does not turn from one kind into the other with it.
    @Test func `on a day some source of which counts data the lane is one of data`() throws {
        let counted = try SessionTrafficTests.counted([(700, 0), (710, 9)], from: 700)
        let night = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 60))
        let seen = try Self.seen(10, 15, gone: 20)
        let both = try SessionTrafficTests.traffic([seen] + counted, and: [night])
        #expect(both.measure == .data)
        #expect(SessionTrafficTests.notable(both) == [0: .notKnown, 11: .exact(9)])
        let before = try SessionTrafficTests.traffic([seen], and: [night], sources: Record.coverage())
        #expect(before.measure == .data && SessionTrafficTests.notable(before) == [0: .notKnown])
    }
}
