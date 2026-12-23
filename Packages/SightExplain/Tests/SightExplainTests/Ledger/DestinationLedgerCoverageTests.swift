// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the ledger says of what Sight could not see: the day's gaps, and how its providers learn of connections.
struct DestinationLedgerCoverageTests {
    let app: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        service = try Places.service("svc-a", host: "api.a.example")
    }

    // MARK: A gap in a connection's life

    /// Where a gap from 30 to 40 falls in the life of a connection, and whether its count is still exact.
    @Test(arguments: [
        (10.0, 20.0 as Double?, true),
        // It ended as the gap began: the end was seen.
        (10, 30, true),
        // It was open when the gap began.
        (10, 30.5, false),
        (10, 35, false),
        (30, 60, false),
        (10, nil, false),
        // It began in the gap or after it.
        (30.5, 60, true),
        (45, nil, true),
    ])
    func `a count is the least it may be when a gap began while the connection was open`(
        _ firstSeen: Double, _ end: Double?, _ isExact: Bool
    ) throws {
        let record = Record(app, service).with {
            $0.firstSeen = firstSeen
            $0.end = end
            $0.lastSeen = end ?? 50
        }
        let expected = isExact
            ? LedgerBytes(sent: .exact(100), received: .exact(200))
            : LedgerBytes(sent: .atLeast(100), received: .atLeast(200))
        #expect(try Ledgers.only(Ledgers.day(of: [record], and: [Marks.gap(30, 40)])).bytes == expected)
        // The same when the record comes after the gap, in a call of its own.
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([Marks.gap(30, 40)])
        try ledger.apply([record.input])
        #expect(try Ledgers.only(ledger.day).bytes == expected)
    }

    @Test func `a gap of the process stream is no gap of the day's and leaves the counts exact`() throws {
        let record = Record(app, service).with { $0.end = 60 }
        let day = try Ledgers.day(of: [record], and: [Marks.gap(30, 40, stream: .processes)])
        #expect(day.coverage.gaps.isEmpty)
        #expect(try Ledgers.only(day).bytes.sent == .exact(100))
        #expect(day.coverage.countsEveryConnection)
    }

    // MARK: The day's gaps

    @Test func `the day lists the gaps that touch it, whole, once each and in time order`() throws {
        let day = try Ledgers.day(of: [], and: [
            Marks.gap(50, 60, .sourceFailed), Marks.gap(20, 25, .switchedOff), Marks.gap(-20, -10, .notRunning),
            Marks.gap(-5, 3, .notRunning), Marks.gap(20, 25, .switchedOff), Marks.gap(-9, 0, .fellBehind),
        ])
        #expect(day.coverage.gaps.map(\.reason) == [.fellBehind, .notRunning, .switchedOff, .sourceFailed])
        #expect(day.coverage.gaps.first?.from == Clock.at(-9))
        #expect(day.coverage.gapsLeftOut == 0)
        #expect(!day.coverage.countsEveryConnection)
    }

    @Test func `a gap before the day takes nothing from a count of the day`() throws {
        let record = Record(app, service).with { $0.firstSeen = -50 }
        let first = record.open(at: 0).with { $0.bytes = Record.carrying(0, 0) }
        let day = try Ledgers.day(of: [first, record], and: [Marks.gap(-20, -10)])
        #expect(try Ledgers.only(day).bytes.sent == .exact(100))
    }

    @Test func `past the most gaps a day lists the rest are counted and no amount is exact`() throws {
        let record = Record(app, service)
        let gaps = try (0 ..< 4).map { try Marks.gap(100 + 10 * Double($0), 105 + 10 * Double($0)) }
        let three = try Ledgers.day(of: [record], and: Array(gaps.prefix(3)), limits: Ledgers.limits(gaps: 3))
        #expect(three.coverage.gapsLeftOut == 0)
        #expect(try Ledgers.only(three).bytes.sent == .exact(100))
        let four = try Ledgers.day(of: [record], and: gaps.reversed(), limits: Ledgers.limits(gaps: 3))
        #expect(four.coverage.gaps == three.coverage.gaps)
        #expect(four.coverage.gapsLeftOut == 1)
        #expect(try Ledgers.only(four).bytes == LedgerBytes(sent: .atLeast(100), received: .atLeast(200)))
        #expect(!four.coverage.countsEveryConnection)
    }

    // MARK: The providers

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
        #expect(exact.longestInterval == nil)
        #expect(exact.countsEveryConnection)
        let mixed = try Ledgers.day(of: [Record(app, service), quicker, sampled]).coverage
        #expect(mixed.existence == [.exact, .sampled])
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
