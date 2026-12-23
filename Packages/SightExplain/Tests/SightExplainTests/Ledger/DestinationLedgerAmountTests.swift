// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// How much an entry's connections carried, and how far that is to be trusted: exact, at least, or not known.
struct DestinationLedgerAmountTests {
    let app: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        service = try Places.service("svc-a", host: "api.a.example")
    }

    /// One way a connection's own count can fall short, and what an entry of it alone, and of it beside a connection of
    /// exactly 100 sent and 200 received, then says.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let alone: LedgerBytes
        let beside: LedgerBytes
        let change: @Sendable (inout Record) -> Void

        init(
            _ testDescription: String,
            alone: LedgerBytes,
            beside: LedgerBytes,
            change: @escaping @Sendable (inout Record) -> Void
        ) {
            self.testDescription = testDescription
            self.alone = alone
            self.beside = beside
            self.change = change
        }
    }

    static func exact(_ sent: UInt64, _ received: UInt64) -> LedgerBytes {
        LedgerBytes(sent: .exact(sent), received: .exact(received))
    }

    static func atLeast(_ sent: UInt64, _ received: UInt64) -> LedgerBytes {
        LedgerBytes(sent: .atLeast(sent), received: .atLeast(received))
    }

    static func notKnown(_ reason: UnknownReason) -> LedgerBytes {
        LedgerBytes(sent: .notKnown(reason), received: .notKnown(reason))
    }

    static let cases: [Case] = [
        Case("known in full", alone: exact(5, 7), beside: exact(105, 207)) {
            $0.bytes = Record.carrying(5, 7)
        },
        Case("known to have carried nothing", alone: exact(0, 0), beside: exact(100, 200)) {
            $0.bytes = Record.carrying(0, 0)
        },
        Case("not reported", alone: notKnown(.notReported), beside: atLeast(100, 200)) {
            $0.bytes = .unknown(.notReported)
        },
        Case("not covered", alone: notKnown(.notCovered), beside: atLeast(100, 200)) {
            $0.bytes = .unknown(.notCovered)
            $0.coverage = Record.coverage(bytes: .unavailable)
        },
        Case("read at looks", alone: atLeast(5, 7), beside: atLeast(105, 207)) {
            $0.bytes = Record.carrying(5, 7)
            $0.coverage = Record.coverage(bytes: .sampled)
        },
        Case("worked out from other facts", alone: notKnown(.notReported), beside: atLeast(100, 200)) {
            $0.bytes = Record.carrying(5, 7)
            $0.coverage = Record.coverage(bytes: .inferred)
        },
        Case("of an end that is not exact", alone: atLeast(5, 7), beside: atLeast(105, 207)) {
            $0.bytes = Record.carrying(5, 7)
            $0.endIsExact = false
        },
        Case("of a start that was not seen", alone: atLeast(5, 7), beside: atLeast(105, 207)) {
            $0.bytes = Record.carrying(5, 7)
            $0.firstSeenIsStart = false
        },
        Case("nothing, of a start that was not seen", alone: notKnown(.notReported), beside: atLeast(100, 200)) {
            $0.bytes = Record.carrying(0, 0)
            $0.firstSeenIsStart = false
        },
    ]

    @Test(arguments: cases)
    func `a sum is exact only when every count is, and not known only when none is`(_ item: Case) throws {
        let short = Record(app, service).with(item.change)
        #expect(try Ledgers.only(Ledgers.day(of: [short])).bytes == item.alone)
        let whole = Record(app, service)
        #expect(try Ledgers.only(Ledgers.day(of: [short, whole])).bytes == item.beside)
        #expect(try Ledgers.only(Ledgers.day(of: [whole, short])).bytes == item.beside)
        // The Agents list says the same of the same connections.
        #expect(try Self.sentInAgentsList([short]) == item.alone.sent)
        #expect(try Self.sentInAgentsList([short, whole]) == item.beside.sent)
    }

    /// What the Agents list says one actor sent, as the ledger says it.
    static func sentInAgentsList(_ records: [Record]) throws -> LedgerAmount {
        let sent = try #require(ActorsToday(records.map { try $0.input }).actors.first).totals.sent
        return switch sent.value {
        case let .known(bytes) where sent.exact != nil: .exact(bytes)
        case let .known(bytes): .atLeast(bytes)
        case let .unknown(reason): .notKnown(reason)
        }
    }

    @Test func `each direction has its own exactness`() throws {
        // Open before the day: 40 was sent by the day's start and 40 still at its first record after it, so nothing
        // was sent between them, while the amount received at the day's start is not known.
        let last = Record(app, service).with {
            $0.firstSeen = -50
            $0.bytes = Record.carrying(140, 900)
        }
        let before = last.open(at: -5).with { $0.bytes = Record.carrying(40, 100) }
        let after = last.open(at: 5).with { $0.bytes = Record.carrying(40, 300) }
        let entry = try Ledgers.only(Ledgers.day(of: [before, after, last]))
        #expect(entry.bytes == LedgerBytes(sent: .exact(100), received: .atLeast(600)))
    }

    @Test func `a later record with no count keeps the last one as the least`() throws {
        let last = Record(app, service).with { $0.bytes = .unknown(.notReported) }
        let counted = last.open(at: 15).with { $0.bytes = Record.carrying(300, 4000) }
        let entry = try Ledgers.only(Ledgers.day(of: [counted, last]))
        #expect(entry.bytes == Self.atLeast(300, 4000))
    }

    @Test func `an open connection's amount is the one last reported`() throws {
        let open = Record(app, service).open(at: 15).with { $0.bytes = Record.carrying(300, 4000) }
        let entry = try Ledgers.only(Ledgers.day(of: [open]))
        #expect(entry.bytes == Self.exact(300, 4000))
        #expect(entry.openConnections == 1)
    }

    @Test func `sums cannot overflow, and one too large for its type is at least that`() throws {
        let most = Record.carrying(.max, .max)
        let records = (0 ..< 3).map { _ in Record(app, service).with { $0.bytes = most } }
        #expect(try Ledgers.only(Ledgers.day(of: Array(records.prefix(1)))).bytes == Self.exact(.max, .max))
        #expect(try Ledgers.only(Ledgers.day(of: records)).bytes == Self.atLeast(.max, .max))
    }

    // MARK: The day's start

    /// A connection open when the day began, whose end says it sent 400 in all: what its records before said it had
    /// sent and when, and what the day says was sent.
    struct Midnight: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let sent: [Double: UInt64]
        let expected: LedgerAmount

        init(_ testDescription: String, _ sent: [Double: UInt64], _ expected: LedgerAmount) {
            self.testDescription = testDescription
            self.sent = sent
            self.expected = expected
        }
    }

    static let midnights: [Midnight] = [
        Midnight("known only to lie between two counts", [-10: 100, 10: 150], .atLeast(250)),
        Midnight("the same before the day and in it", [-10: 100, 10: 100], .exact(300)),
        Midnight("counted at the day's start itself", [0: 100], .exact(300)),
        Midnight("counted in the day only at its end", [-10: 100], .notKnown(.notReported)),
        Midnight("counted only at its end", [:], .notKnown(.notReported)),
        Midnight("nothing since the day began", [-10: 400], .exact(0)),
        Midnight("a count that went back", [-10: 500, 10: 500], .notKnown(.notReported)),
    ]

    @Test(arguments: midnights)
    func `a connection open when the day began counts only what it carried since`(_ item: Midnight) throws {
        let ended = Record(app, service).with {
            $0.firstSeen = -50
            $0.bytes = Record.carrying(400, 0)
        }
        let open = item.sent.map { time, sent in
            ended.open(at: time).with { $0.bytes = Record.carrying(sent, 0) }
        }
        let entry = try Ledgers.only(Ledgers.day(of: open + [ended]))
        #expect(entry.bytes.sent == item.expected)
        #expect(try Self.sentInAgentsList(open + [ended]) == item.expected)
        // Its own amount falls short, and it is still every connection there was.
        #expect(entry.connections == .exact(1))
        #expect(entry.firstSeen == Clock.start)
        #expect(entry.lastActivity == Clock.at(20))
    }

    @Test func `a connection still open since before the day is in it, with no amount`() throws {
        let open = Record(app, service).open(at: -10).with { $0.firstSeen = -50 }
        let entry = try Ledgers.only(Ledgers.day(of: [open]))
        #expect(entry.openConnections == 1)
        #expect(entry.bytes == Self.notKnown(.notReported))
        #expect(entry.firstSeen == Clock.start && entry.lastActivity == Clock.start)
    }

    @Test(arguments: [(-0.5, 0), (0, 1), (0.5, 1)])
    func `a connection that ended before the day is not in it`(_ end: Double, _ expected: Int) throws {
        let record = Record(app, service).with {
            $0.firstSeen = -50
            $0.end = end
        }
        #expect(try Ledgers.day(of: [record]).entries.count == expected)
    }
}
