// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the ledger says of what Sight could not see: the gaps in the time it covers, which make every total of it the
/// least there may have been, and how its providers learn of connections.
struct DestinationLedgerCoverageTests {
    let app: Subject
    let agent: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        agent = try Actors.agent(ActorID(), session: SessionID())
        service = try Places.service("svc-a", host: "api.a.example")
    }

    /// The totals of an entry of one plain connection, when it is all there was and when it may not be.
    static let all = Totals(connections: .exact(1), bytes: LedgerBytes(sent: .exact(100), received: .exact(200)))
    static let least = Totals(
        connections: .atLeast(1), bytes: LedgerBytes(sent: .atLeast(100), received: .atLeast(200))
    )

    struct Totals: Equatable {
        let connections: LedgerCounted
        let bytes: LedgerBytes

        init(connections: LedgerCounted, bytes: LedgerBytes) {
            self.connections = connections
            self.bytes = bytes
        }

        init(_ entry: LedgerEntry) {
            self.init(connections: entry.connections, bytes: entry.bytes)
        }
    }

    // MARK: A gap in the day

    /// Where a connection falls beside a gap from 30 to 40. It makes no difference: what Sight cannot say is that the
    /// place was not reached while nobody watched.
    @Test(arguments: [
        (10.0, 20.0 as Double?), (10, 30), (10, 35), (10, 60), (10, nil), (30, 60), (35, 60), (40, 60), (45, 60),
        (45, nil),
    ])
    func `a gap in the day makes every place's totals lower bounds, wherever its own connections fall`(
        _ firstSeen: Double,
        _ end: Double?
    ) throws {
        let record = Record(app, service).with {
            $0.firstSeen = firstSeen
            $0.end = end
            $0.lastSeen = end ?? 50
        }
        #expect(try Totals(Ledgers.only(Ledgers.day(of: [record]))) == Self.all)
        #expect(try Totals(Ledgers.only(Ledgers.day(of: [record], and: [Marks.gap(30, 40)]))) == Self.least)
        // The same whichever comes first, in a call of its own.
        for inputs in try [[record.input, Marks.gap(30, 40)], [Marks.gap(30, 40), record.input]] {
            var ledger = DestinationLedger(start: Clock.start)
            for input in inputs {
                ledger.apply([input])
            }
            #expect(try Totals(Ledgers.only(ledger.day)) == Self.least)
        }
    }

    /// Whether the reason is known or not: nothing may be said of a gap nobody can explain but that it may have hidden
    /// something.
    @Test(arguments: Marks.reasons)
    func `a gap for any reason makes the day's totals lower bounds, as something may have been missed in it`(
        _ reason: Observed<GapReason>
    ) throws {
        let mayHaveMissed = Marks.mayHaveMissed(reason)
        let day = try Ledgers.day(of: [Record(app, service)], and: [Marks.gap(30, 40, because: reason)])
        #expect(day.coverage.gaps.map(\.reason) == [reason])
        #expect(day.coverage.mayHaveMissed == mayHaveMissed)
        #expect(day.coverage.countsEveryConnection == !mayHaveMissed)
        #expect(try Totals(Ledgers.only(day)) == (mayHaveMissed ? Self.least : Self.all))
    }

    /// Gaps with the same two times, given in both orders, twice and past the most the day lists.
    @Test func `gaps that differ in their reason alone are each listed, in an order of the ledger's own`() throws {
        let gaps = try Marks.reasons.map { try Marks.gap(30, 40, because: $0) }
        let day = try Ledgers.day(of: [], and: gaps)
        #expect(Set(day.coverage.gaps.map(\.reason)) == Set(Marks.reasons))
        #expect(day.coverage.gaps.map(\.reason.isKnown) == Marks.reasons.map(\.isKnown), "the known ones first")
        #expect(try Ledgers.day(of: [], and: gaps.reversed() + gaps).coverage.gaps == day.coverage.gaps)
        let one = try Ledgers.day(of: [], and: gaps.reversed(), limits: Ledgers.limits(gaps: 1))
        #expect(one.coverage.gaps == Array(day.coverage.gaps.prefix(1)))
        #expect(one.coverage.gapsLeftOut == gaps.count - 1)
    }

    /// "At least nothing" says nothing, and nothing cannot be said of a day Sight did not watch throughout.
    @Test func `nothing sent to a place is not known on a day with a gap`() throws {
        let record = Record(app, service).with { $0.bytes = Record.carrying(0, 200) }
        #expect(try Ledgers.only(Ledgers.day(of: [record])).bytes.sent == .exact(0))
        let bytes = try Ledgers.only(Ledgers.day(of: [record], and: [Marks.gap(30, 40)])).bytes
        #expect(bytes == LedgerBytes(sent: .notKnown(.notReported), received: .atLeast(200)))
    }

    @Test func `a gap of the process stream is no gap of the day's and leaves the totals exact`() throws {
        let record = Record(app, service).with { $0.end = 60 }
        let day = try Ledgers.day(of: [record], and: [Marks.gap(30, 40, stream: .processes)])
        #expect(day.coverage.gaps.isEmpty)
        #expect(try Totals(Ledgers.only(day)) == Self.all)
        #expect(day.coverage.countsEveryConnection)
    }

    @Test func `the day lists the gaps that lie in it or in part of it, whole, once each and in time order`() throws {
        let day = try Ledgers.day(of: [], and: [
            Marks.gap(50, 60, .sourceFailed), Marks.gap(20, 25, .switchedOff), Marks.gap(-20, -10, .notRunning),
            Marks.gap(-5, 3, .notRunning), Marks.gap(20, 25, .switchedOff), Marks.gap(-9, 0, .fellBehind),
        ])
        #expect(day.coverage.gaps.map(\.reason) == [.known(.notRunning), .known(.switchedOff), .known(.sourceFailed)])
        #expect(day.coverage.gaps.first?.from == Clock.at(-5))
        #expect(day.coverage.gapsLeftOut == 0)
        #expect(!day.coverage.countsEveryConnection)
    }

    @Test(arguments: [(-20.0, -10.0, true), (-20, 0, true), (-20, 0.5, false)])
    func `a gap that ended before the day or as it began takes nothing from its totals`(
        _ from: Double, _ to: Double, _ isAll: Bool
    ) throws {
        let record = Record(app, service).with { $0.firstSeen = -50 }
        let first = record.open(at: 0).with { $0.bytes = Record.carrying(0, 0) }
        let day = try Ledgers.day(of: [first, record], and: [Marks.gap(from, to)])
        #expect(try Totals(Ledgers.only(day)) == (isAll ? Self.all : Self.least))
    }

    @Test func `past the most gaps a day lists the rest are counted`() throws {
        let gaps = try (0 ..< 4).map { try Marks.gap(100 + 10 * Double($0), 105 + 10 * Double($0)) }
        let three = try Ledgers.day(of: [], and: Array(gaps.prefix(3)), limits: Ledgers.limits(gaps: 3))
        #expect(three.coverage.gapsLeftOut == 0)
        let four = try Ledgers.day(of: [], and: gaps.reversed(), limits: Ledgers.limits(gaps: 3))
        #expect(four.coverage.gaps == three.coverage.gaps)
        #expect(four.coverage.gapsLeftOut == 1)
        // One that is not listed is taken to hide connections, whatever its reason.
        let none = try Ledgers.day(of: [Record(app, service)], and: [gaps[0]], limits: Ledgers.limits(gaps: 0))
        #expect(none.coverage.gaps.isEmpty && none.coverage.mayHaveMissed)
        #expect(try Totals(Ledgers.only(none)) == Self.least)
    }

    // MARK: A gap in a session's life

    /// Where a gap from 30 to 40 falls beside the life of a session whose one connection was from 10 to 20.
    @Test(arguments: [
        (5.0, nil as Double?, false),
        (5, 60, false),
        (5, 35, false),
        // The session's last program had ended as the gap began.
        (5, 30, true),
        (5, 25, true),
        // The session began as the gap ended, or after it: its connection cannot be from then, but it is its own.
        (40, 60, true),
        (45, nil, true),
        (39, nil, false),
    ])
    func `a session's totals are the least there may have been when a gap lies in its life, not elsewhere in the day`(
        _ began: Double, _ end: Double?, _ isAll: Bool
    ) throws {
        let life = LedgerScope.Life(start: .began(Clock.at(began)), foundGone: end.map(Clock.at))
        let day = try Ledgers.day(
            of: [Record(agent, service)], and: [Marks.gap(30, 40)], scope: LedgerScope(agent, life: life)
        )
        #expect(day.coverage.gaps.isEmpty == isAll)
        #expect(day.coverage.countsEveryConnection == isAll)
        #expect(try Totals(Ledgers.only(day)) == (isAll ? Self.all : Self.least))
        // Its actor's ledger is of the whole day.
        let actor = try Ledgers.day(
            of: [Record(agent, service)], and: [Marks.gap(30, 40)], scope: .actor(agent.id, account: .person)
        )
        #expect(try Totals(Ledgers.only(actor)) == Self.least)
    }

    @Test func `a session that was already running when Sight first saw it has no exact total`() throws {
        let scope = LedgerScope(agent, life: LedgerScope.Life(start: .seenSince(Clock.at(5))))
        let day = try Ledgers.day(of: [Record(agent, service)], scope: scope)
        #expect(day.coverage.gaps.isEmpty && !day.coverage.time.startWasSeen)
        #expect(!day.coverage.countsEveryConnection)
        #expect(try Totals(Ledgers.only(day)) == Self.least)
        #expect(try Ledgers.day(of: [Record(agent, service)]).coverage.time.startWasSeen)
    }

    @Test func `a session that began before the day is covered from the day's start`() throws {
        let scope = LedgerScope(agent, life: LedgerScope.Life(start: .began(Clock.at(-90))))
        let gaps = try [Marks.gap(-80, -70), Marks.gap(-20, 0)]
        #expect(try Ledgers.day(of: [Record(agent, service)], and: gaps, scope: scope).coverage.countsEveryConnection)
    }

    // MARK: The providers

    /// How a provider learned of one of a place's connections or of whose it was, whether the totals of the place are
    /// then all there was, and whether those of a place whose connections were all told of are. One told of at a look
    /// proves that others may have been missed, wherever they went; whose it was says nothing of another place. How
    /// a provider learns names or amounts says nothing of how many there were.
    @Test(arguments: [
        (Record.coverage(), true, true),
        (Record.coverage(existence: .sampled), false, false),
        (Record.coverage(existence: .inferred), false, false),
        (Record.coverage(processes: .sampled), false, true),
        (Record.coverage(processes: .inferred), false, true),
        (Record.coverage(names: .inferred), true, true),
    ])
    func `totals are lower bounds when a connection was learned of at looks`(
        _ coverage: ConnectionCoverage, _ isAll: Bool, _ isAllElsewhere: Bool
    ) throws {
        let looked = Record(app, service).with {
            $0.bytes = Record.carrying(0, 0)
            $0.coverage = coverage
            $0.interval = coverage.existence == .sampled ? .seconds(5) : nil
        }
        let elsewhere = try Record(app, Places.host("files.drop.example"))
        let day = try Ledgers.day(of: [Record(app, service), looked, elsewhere])
        let entry = try #require(day.entries.first { $0.connections.number == 2 })
        #expect(entry.connections == LedgerCounted(2, isExact: isAll))
        #expect(entry.bytes.sent == (isAll ? .exact(100) : .atLeast(100)))
        let other = try #require(day.entries.first { $0.connections.number == 1 })
        #expect(Totals(other) == (isAllElsewhere ? Self.all : Self.least))
        #expect(day.coverage.countsEveryConnection == isAll)
        #expect(day.coverage.mayHaveMissed == !isAllElsewhere)
    }

    /// A morning of looks and then a source that tells of every connection: what the place first seen in the afternoon
    /// adds up to is the least there may have been, as it may have been reached between two looks.
    @Test func `a place first seen after a morning of looks has no exact total`() throws {
        let morning = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 40))
        let afternoon = Record(app, service).with { ($0.firstSeen, $0.end) = (50, 60) }
        let day = try Ledgers.day(of: [afternoon], and: [morning])
        #expect(try Totals(Ledgers.only(day)) == Self.least)
        #expect(try day.coverage.looks == [Marks.looks(0, 40)])
        #expect(day.coverage.existence == [.exact] && !day.coverage.countsEveryConnection)
    }

    /// One given while it goes on is given again when it is over, and the two may come in either order.
    @Test func `a stretch of looks is listed once, over when a later account says so`() throws {
        let accounts = try [Marks.looks(10, nil, every: nil), Marks.looks(10, 40), Marks.looks(10, 30)]
        for order in [accounts, accounts.reversed()] {
            let day = Ledgers.day(order.map { .lookedOnly($0) })
            #expect(try day.coverage.looks == [Marks.looks(10, 40)] && day.coverage.looksLeftOut == 0)
        }
        // It was over before the session began, though it went on when it was first given.
        let scope = LedgerScope(agent, life: LedgerScope.Life(start: .began(Clock.at(45))))
        let inputs = accounts.map { BurstGrouper.Input.lookedOnly($0) }
        #expect(try Ledgers.day(of: [Record(agent, service)], and: inputs, scope: scope).coverage.countsEveryConnection)
    }

    @Test func `past the most stretches of looks a day lists the rest are counted, and make its totals the least`(
    ) throws {
        let stretches = try (0 ..< 4).map { index in
            try BurstGrouper.Input.lookedOnly(Marks.looks(100 + 10 * Double(index), 105 + 10 * Double(index)))
        }
        let four = try Ledgers.day(of: [], and: stretches.reversed(), limits: Ledgers.limits(gaps: 3))
        #expect(four.coverage.looks.map(\.from) == [100, 110, 120].map(Clock.at) && four.coverage.looksLeftOut == 1)
        // A session that was over before any of them: one that is not listed is still taken to hide some.
        let scope = LedgerScope(agent, life: LedgerScope.Life(start: .began(Clock.at(5)), foundGone: Clock.at(50)))
        for (limit, isAll) in [(4, true), (3, false)] {
            let day = try Ledgers.day(
                of: [Record(agent, service)], and: stretches, scope: scope, limits: Ledgers.limits(gaps: limit)
            )
            #expect(day.coverage.looks.isEmpty && day.coverage.mayHaveMissed == !isAll)
        }
    }

    @Test func `the day has every coverage its connections came with, and the longest time between looks`() throws {
        let sampled = Record(app, service).with {
            $0.coverage = ConnectionActivityTests.samplingCoverage
            $0.bytes = .unknown(.notCovered)
            $0.interval = .seconds(5)
        }
        let quicker = sampled.with {
            $0.id = ConnectionID()
            $0.interval = .seconds(1)
        }
        let exact = try Ledgers.day(of: [Record(app, service)]).coverage
        #expect(exact.existence == [.exact] && exact.names == [.exact] && exact.bytes == [.exact])
        #expect(exact.processes == [.exact])
        #expect(exact.longestInterval == nil)
        #expect(exact.countsEveryConnection)
        let mixed = try Ledgers.day(of: [Record(app, service), quicker, sampled]).coverage
        #expect(mixed.existence == [.exact, .sampled])
        #expect(mixed.processes == [.exact, ConnectionActivityTests.samplingCoverage.process])
        #expect(mixed.names == [.exact, .unavailable])
        #expect(mixed.bytes == [.exact, .unavailable])
        #expect(mixed.longestInterval == .seconds(5))
        #expect(!mixed.countsEveryConnection)
    }

    @Test func `a day with no connection says nothing of what its providers cover`() {
        let day = Ledgers.day([])
        #expect(day.entries.isEmpty)
        #expect(day.coverage.existence.isEmpty)
        #expect(!day.coverage.countsEveryConnection)
    }

    @Test func `the day is read through the latest watermark that read the connection stream`() {
        #expect(Ledgers.day([]).coverage.readThrough == .unknown(.notReported))
        let blind = Watermark(connections: .unknown(.notCovered), processes: .known(Clock.at(9)), now: Clock.at(9))
        #expect(Ledgers.day([.watermark(blind)]).coverage.readThrough == .unknown(.notCovered))
        let day = Ledgers.day([Marks.watermark(30), .watermark(blind), Marks.watermark(20)])
        #expect(day.coverage.readThrough == .known(Clock.at(30)))
    }
}
