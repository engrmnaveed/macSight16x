// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing
@testable import TrafficLab

/// The comparing itself, on made-up connections and records: each fault that a run could have is planted once, and is
/// found as what it is.
struct LabLedgerTests {
    static let one = SessionRoot(
        process: ProcessKey(pid: 100, startMicroseconds: 1), agent: AgentKey(rawValue: "lab-agent-one"),
        rule: .codeSignature
    )
    static let other = SessionRoot(
        process: ProcessKey(pid: 200, startMicroseconds: 2), agent: AgentKey(rawValue: "lab-agent-one"),
        rule: .codeSignature
    )
    static let browser = ProcessKey(pid: 300, startMicroseconds: 3)
    static let end = Duration.seconds(1_000_000)

    /// Looks every second from the first to the thirtieth, each reading for ten milliseconds.
    static let looks = (1 ... 30).map { Look(start: .seconds($0), end: .seconds($0) + .milliseconds(10)) }

    static func ledger() -> LabLedger {
        var ledger = LabLedger(sessions: [.first: one, .beside: other], browser: browser, interval: .seconds(1))
        ledger.take(looks: looks)
        return ledger
    }

    /// A connection that was open from one time to another.
    static func served(
        _ number: Int,
        _ owner: LabOwner,
        from: Double,
        to end: Double,
        port: UInt16 = 50000
    ) -> ServedConnection {
        ServedConnection(
            owner: owner, number: number, clientPort: port, accepted: .seconds(from), answered: .seconds(end),
            closed: .seconds(end) + .milliseconds(1)
        )
    }

    /// The record of one.
    static func sighting(
        _ end: Sighting.End,
        under session: SessionRoot?,
        from: Double,
        to last: Double,
        isOver: Bool = true,
        process: ProcessKey? = nil
    ) -> Sighting {
        Sighting(
            end: end, process: process, session: session, firstSeen: .seconds(from), lastSeen: .seconds(last),
            isOver: isOver, isProvisional: false
        )
    }

    /// What is found of one lasting connection of an owner and the records given. The server's own end has the record
    /// it
    /// should, unless others are given.
    static func findings(
        _ owner: LabOwner,
        from: Double,
        to end: Double,
        _ sightings: [Sighting],
        serverEnds: [Sighting]? = nil,
        gaps: [LabGap] = []
    ) -> Findings {
        let serverEnds = serverEnds ?? [sighting(.server(owner, port: 50000), under: nil, from: from, to: end)]
        var ledger = ledger()
        ledger.take(planned: [PlannedConnection(number: 1, owner: owner, maker: .lasting, hold: 100)])
        ledger.take(served: [served(1, owner, from: from, to: end)])
        ledger.take(gaps: gaps)
        ledger.take(sightings: sightings + serverEnds)
        ledger.settle(before: Self.end)
        return ledger.findings
    }

    @Test func `a connection under its owner's session is where it belongs`() {
        let found = Self.findings(.first, from: 2.5, to: 4.5, [
            Self.sighting(.client(.first, port: 50000), under: Self.one, from: 3, to: 5),
        ])
        #expect(found.made == 1)
        #expect(found.right == 1)
        #expect(found.openAcrossALook == 1)
        #expect(found.long == 1)
        #expect(LabRules(holdsShares: false).broken(found).isEmpty)
    }

    @Test func `so is one of a program in no session under none`() {
        let found = Self.findings(.program, from: 2.5, to: 4.5, [
            Self.sighting(.client(.program, port: 50000), under: nil, from: 3, to: 5),
        ])
        #expect(found.right == 1)
        #expect(LabRules(holdsShares: false).broken(found).isEmpty)
    }

    /// The two sessions are of one agent: a mistake between them is one all the same.
    @Test(arguments: [(LabOwner.first, other), (.program, one)])
    func `a connection under another session is wrong`(owner: LabOwner, session: SessionRoot) {
        let found = Self.findings(owner, from: 2.5, to: 3.5, [
            Self.sighting(.client(owner, port: 50000), under: session, from: 3, to: 4),
        ])
        #expect(found.wrong == [owner: 1])
        #expect(found.right == 0)
        #expect(LabRules(holdsShares: false).broken(found).count == 1)
    }

    @Test func `one under no session counts, and breaks the rule only where a look could see it`() {
        for (from, breaks) in [(2.5, true), (3.1, false)] {
            let found = Self.findings(.first, from: from, to: 3.5, [
                Self.sighting(.client(.first, port: 50000), under: nil, from: 3, to: 4),
            ])
            #expect(found.underNone == [.first: 1])
            #expect(found.openAcrossALookUnderNone == (breaks ? 1 : 0))
            #expect(LabRules(holdsShares: false).broken(found).isEmpty == !breaks)
        }
    }

    /// A look has to read while the connection is surely open, from its first moment to its last.
    @Test(arguments: [(2.5, 3.5, true), (3.005, 3.9, false), (2.5, 3.005, false), (3.1, 3.9, false)])
    func `one that no record tells of breaks the rule only where a look could see it`(
        from: Double, to end: Double, breaks: Bool
    ) {
        let found = Self.findings(.first, from: from, to: end, [])
        #expect(found.seen == 0)
        #expect(found.openAcrossALookUnseen == (breaks ? 1 : 0))
        #expect(LabRules(holdsShares: false).broken(found).isEmpty == !breaks)
    }

    @Test func `one that lives long enough for every look is missed only inside a gap`() {
        // No look came between the thirtieth second and the end.
        #expect(Self.findings(.first, from: 40, to: 42.5, []).longUnseenOutsideGaps == 1)
        let gap = LabGap(from: .seconds(30), to: .seconds(45))
        let excused = Self.findings(.first, from: 40, to: 42.5, [], gaps: [gap])
        #expect(excused.long == 1)
        #expect(excused.longUnseenOutsideGaps == 0)
        #expect(excused.livesInAGap == 1)
        #expect(excused.lives.isEmpty)
        #expect(Self.findings(.first, from: 40, to: 41.5, []).long == 0)
    }

    @Test func `what is reported twice, or was never made, matches nothing`() {
        let record = Self.sighting(.client(.first, port: 50000), under: Self.one, from: 3, to: 4)
        #expect(Self.findings(.first, from: 2.5, to: 3.5, [record, record]).unmatched == 1)
        let elsewhere = Self.sighting(.client(.first, port: 50001), under: Self.one, from: 3, to: 4)
        let found = Self.findings(.first, from: 2.5, to: 3.5, [elsewhere])
        #expect(found.unmatched == 1)
        #expect(found.openAcrossALookUnseen == 1)
        let later = Self.sighting(.client(.first, port: 50000), under: Self.one, from: 20, to: 21)
        #expect(Self.findings(.first, from: 2.5, to: 3.5, [later]).unmatched == 1)
        let neither = Self.sighting(.other, under: nil, from: 3, to: 4)
        #expect(Self.findings(.first, from: 3.1, to: 3.5, [neither]).unmatched == 1)
    }

    @Test func `a port used again goes with the connection of its time`() {
        var ledger = Self.ledger()
        ledger.take(planned: [1, 2].map { PlannedConnection(number: $0, owner: .first, maker: .lasting, hold: 100) })
        ledger.take(served: [
            Self.served(1, .first, from: 2.5, to: 3.5), Self.served(2, .first, from: 12.5, to: 13.5),
        ])
        ledger.take(sightings: [
            Self.sighting(.client(.first, port: 50000), under: Self.other, from: 13, to: 14),
            Self.sighting(.client(.first, port: 50000), under: Self.one, from: 3, to: 4),
        ])
        ledger.settle(before: Self.end)
        #expect(ledger.findings.right == 1)
        #expect(ledger.findings.wrong == [.first: 1])
        #expect(ledger.findings.unmatched == 0)
    }

    // MARK: The server's ends and the browser's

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

    // MARK: Ends, looks and gaps

    @Test func `a record that never ended is told of`() {
        let found = Self.findings(.first, from: 2.5, to: 3.5, [
            Self.sighting(.client(.first, port: 50000), under: Self.one, from: 3, to: 3, isOver: false),
        ])
        #expect(found.neverEnded == 1)
        #expect(found.right == 1)
    }

    /// The looks stop for five seconds. The gap begins at the look before, or a second later where that one was held
    /// up.
    @Test(arguments: [(nil, 1), (30.0, 0), (31.9, 0), (32.5, 1)])
    func `a span without a look has to have a gap`(gapFrom: Double?, untold: Int) {
        var ledger = Self.ledger()
        ledger.take(looks: [Look(start: .seconds(35), end: .seconds(35.01))])
        ledger.take(gaps: gapFrom.map { [LabGap(from: .seconds($0), to: .seconds(35))] } ?? [])
        ledger.settle(before: Self.end)
        #expect(ledger.findings.spansWithoutALook == 1)
        #expect(ledger.findings.spansWithoutAGap == untold)
        #expect(LabLedger.uncovered(
            LabGap(from: .seconds(10), to: .seconds(20)),
            by: [
                LabGap(from: .seconds(15), to: .seconds(16)), LabGap(from: .seconds(5), to: .seconds(11)),
                LabGap(from: .seconds(14), to: .seconds(15.5)), LabGap(from: .seconds(19), to: .seconds(30)),
            ]
        ) == .seconds(6))
    }

    /// A soak compares a minute at a time and a check all at once, and both have to come to the same.
    @Test func `compared in parts it comes to the same as at once`() {
        var generator = SystemRandomNumberGenerator()
        let made = (1 ... 400).map { number in
            let from = Double.random(in: 0 ... 290, using: &generator)
            return Self.served(
                number, [.first, .beside, .program].randomElement(using: &generator)!, from: from,
                to: from + Double.random(in: 0.05 ... 3, using: &generator), port: UInt16(40000 + number % 300)
            )
        }
        let looks = (1 ... 300).filter { $0 % 50 > 4 }.map { Look(
            start: .seconds($0),
            end: .milliseconds($0 * 1000 + 20)
        ) }
        let gaps = (1 ... 5).map { LabGap(from: .seconds($0 * 50 - 1), to: .seconds($0 * 50 + 5)) }
        let clients = made.enumerated().filter { $0.offset % 5 != 0 }.map { index, one in
            Self.sighting(
                .client(one.owner, port: one.clientPort), under: [Self.one, Self.other, nil][index % 3],
                from: one.accepted / .seconds(1), to: one.closed / .seconds(1)
            )
        }
        let records = clients + made.filter { $0.number % 7 != 0 }.map { one in
            Self.sighting(
                .server(one.owner, port: one.clientPort), under: nil, from: one.accepted / .seconds(1),
                to: one.closed / .seconds(1)
            )
        }
        func compared(at times: [Duration]) -> Findings {
            var ledger = LabLedger(
                sessions: [.first: Self.one, .beside: Self.other],
                browser: nil,
                interval: .seconds(1)
            )
            ledger.take(planned: made.map {
                PlannedConnection(number: $0.number, owner: $0.owner, maker: .lasting, hold: $0.number % 4)
            })
            var from = Duration.zero
            for time in times {
                let isNew = { (moment: Duration) in moment > from && moment <= time }
                ledger.take(served: made.filter { isNew($0.closed) })
                ledger.take(looks: looks.filter { isNew($0.end) })
                ledger.take(gaps: gaps.filter { isNew($0.to) })
                ledger.take(sightings: records.filter { isNew($0.firstSeen) })
                ledger.settle(before: time - .seconds(10))
                from = time
            }
            ledger.settle(before: Self.end)
            return ledger.findings
        }
        let atOnce = compared(at: [Self.end])
        var inParts = compared(at: (1 ... 11).map { .seconds($0 * 30) })
        #expect(atOnce.made == 400)
        #expect(atOnce.wrongInAll > 0 && atOnce.openAcrossALookUnseen > 0 && atOnce.spansWithoutALook > 0)
        // The sums of chances are added up in another order.
        for (hold, life) in atOnce.lives {
            #expect(abs(life.rule - (inParts.lives[hold]?.rule ?? 0)) < 1e-6)
            inParts.lives[hold]?.expected = life.expected
        }
        #expect(inParts == atOnce)
    }
}
