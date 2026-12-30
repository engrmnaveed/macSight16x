// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing
@testable import TrafficLab

/// The server's ends and the browser's connections, which are compared one by one like all others.
extension LabLedgerTests {
    /// The record of the client's end that goes with a connection of the first session's.
    private static let client = sighting(.client(.first, port: 50000), under: one, from: 3, to: 4)

    /// Each end of the server's has one record, under no session, wherever a look could see it.
    @Test func `the server's own end is reported once, and under no session`() {
        func found(_ ends: [Sighting], from: Double = 2.5) -> Findings {
            Self.findings(.first, from: from, to: 3.5, [Self.client], serverEnds: ends)
        }
        func end(_ port: UInt16, under session: SessionRoot? = nil) -> Sighting {
            Self.sighting(.server(.first, port: port), under: session, from: 3, to: 4)
        }
        let good = found([end(50000)])
        #expect(good.serverEnds == 1)
        #expect(LabRules(holdsShares: false).broken(good).isEmpty)

        let twice = found([end(50000), end(50000)])
        #expect(twice.serverEnds == 1 && twice.unmatched == 1)
        #expect(LabRules(holdsShares: false).broken(twice).count == 1)

        #expect(found([end(50000, under: Self.one)]).wrongInAll == 1)
        #expect(found([end(50001)]).unmatched == 1)
        #expect(found([]).serverEndsUnseen == 1)
        #expect(found([], from: 3.1).serverEndsUnseen == 0)
    }

    /// What is found of three of the browser's connections, open side by side, and the records given of them.
    private static func browsers(_ records: [Sighting]) -> Findings {
        var ledger = ledger()
        let made = [(2.5, 4.5), (3.3, 5.3), (4.1, 6.1)].enumerated().map { index, times in
            served(index + 1, .browser, from: times.0, to: times.1, port: 50000 + UInt16(index))
        }
        ledger.take(planned: made.map {
            PlannedConnection(number: $0.number, owner: .browser, maker: .lasting, hold: 2000)
        })
        ledger.take(served: made)
        ledger.take(sightings: records + made.map {
            sighting(.server(.browser, port: $0.clientPort), under: nil, from: 3, to: 6)
        })
        ledger.settle(before: end)
        return ledger.findings
    }

    /// The record of one of the browser's, first seen by a look: nothing in it says which it is.
    private static func kept(from: Double, under session: SessionRoot? = nil) -> Sighting {
        sighting(.notKept, under: session, from: from, to: from + 2, process: browser)
    }

    @Test func `each of the browser's is reported once, under no session, without where it went`() {
        let records = [Self.kept(from: 5), Self.kept(from: 3), Self.kept(from: 4)]
        let good = Self.browsers(records)
        #expect(good.browserMade == 3 && good.browserSeen == 3 && good.right == 3)
        #expect(good.lives.isEmpty)
        #expect(LabRules(holdsShares: false).broken(good).isEmpty)
    }

    /// One of them, or every one: as many are too many as were stored again.
    @Test(arguments: [1, 3])
    func `one of the browser's that is stored twice is noticed`(again: Int) {
        let records = [Self.kept(from: 3), Self.kept(from: 4), Self.kept(from: 5)]
        let found = Self.browsers(records + records.prefix(again))
        #expect(found.browserSeen == 3)
        #expect(found.unmatched == again)
        #expect(LabRules(holdsShares: false).broken(found).count == 1)
    }

    @Test func `one of the browser's under a session is wrong`() {
        let found = Self.browsers([Self.kept(from: 3), Self.kept(from: 4, under: Self.one), Self.kept(from: 5)])
        #expect(found.wrong == [.browser: 1])
        #expect(LabRules(holdsShares: false).broken(found).count == 1)
    }

    @Test func `one of the browser's that no record tells of is noticed`() {
        #expect(Self.browsers([Self.kept(from: 3), Self.kept(from: 4)]).openAcrossALookUnseen == 1)
    }

    @Test func `where the browser went is told of, and what another lost of where it went`() {
        let told = Self.sighting(.client(.browser, port: 50000), under: nil, from: 3, to: 5, process: Self.browser)
        let found = Self.browsers([told, Self.kept(from: 4), Self.kept(from: 5)])
        #expect(found.browserFarEnds == 1)
        #expect(found.browserSeen == 3 && found.unmatched == 0)
        for process in [Self.one.process, nil] {
            let lost = Self.sighting(.notKept, under: nil, from: 3, to: 4, process: process)
            #expect(Self.findings(.first, from: 2.5, to: 3.5, [lost]).farEndsLost == 1)
        }
    }
}
