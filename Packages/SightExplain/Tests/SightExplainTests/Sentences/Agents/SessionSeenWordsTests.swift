// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a session's page says of how much of the session Sight could see.
struct SessionSeenWordsTests {
    static func day(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        limits: DestinationLedger.Limits = .standard
    ) throws -> LedgerDay {
        try Sessions.day(records, and: others, start: start, limits: limits)
    }

    // MARK: A page that could not be read again

    @Test func `a page that could not be read again says so, and how old it is`() {
        let now = SampleTime.now
        func words(_ lastRead: Date) -> String {
            Sentence.sessionNotReadAgain(lastRead: lastRead, now: now, context: Formats24.context).text
        }
        let start = "Sight couldn't read this session again."
        #expect(words(now) == "\(start) This is how it was at 10:02.")
        // However short ago: "4 min ago" would grow old on a page nothing reads again.
        #expect(words(now - 240) == "\(start) This is how it was at 09:58.")
        #expect(words(now - 86400) == "\(start) This is how it was yesterday at 10:02.")
        #expect(words(now - 2 * 86400) == "\(start) This is how it was on 7 Dec at 10:02.")
        #expect(words(Date(timeIntervalSince1970: .infinity)) == start)
    }

    @Test func `its state says when it was so`() {
        let now = SampleTime.now
        func words(_ lastRead: Date) -> String {
            Sentence.sessionState(
                Sentence(body: "Working for 50 min"),
                asOf: lastRead,
                now: now,
                context: Formats24.context
            ).text
        }
        #expect(words(now) == "Working for 50 min, as of 10:02")
        #expect(words(now - 86400) == "Working for 50 min, as of yesterday at 10:02")
        #expect(words(now - 2 * 86400) == "Working for 50 min, as of 7 Dec at 10:02")
        #expect(words(Date(timeIntervalSince1970: .infinity)) == "Working for 50 min")
    }

    // MARK: Why the figures are the least there were

    @Test func `the page's line says how far the connections were read, and that Sight only looks`() throws {
        let context = Sessions.context
        func notice(_ day: LedgerDay, _ source: Coverage) -> String? {
            Sentence.sessionNotice(day, source: source, context: context)?.text
        }
        let looking = "Sight looks every 5 seconds, so short connections can be missed."
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(0, nil))
        let sampled = try Self.day([Sessions.sampled(LedgerWords.address(9, .notCovered), from: 0)], and: [looks])
        #expect(notice(sampled, .sampled) == looking)
        #expect(try notice(Self.day([], and: [looks]), .sampled) == looking)
        // With no stretch and no connection only the source says that it looks at intervals.
        #expect(try notice(Self.day([]), .sampled) == "Sight looks at intervals, so short connections can be missed.")
        #expect(try notice(Self.day([Sessions.service("GitHub")]), .exact) == nil)
        #expect(try notice(Self.day([]), .exact) == nil)

        // Read less far than now: both, that first.
        let seen = try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 0).input
        let inputs = [seen, looks, Marks.watermark(60)]
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: .began(Clock.at(0))))
        let behind = Ledgers.day(inputs, scope: scope, at: 600)
        let line = try #require(Sentence.connectionsBehind(behind, context: context)?.text)
        #expect(notice(behind, .sampled) == "\(line) \(looking)")
    }

    /// Four hours in which Sight was not running are no small reason beside "at least", and that Sight only looks from
    /// time to time would stand in for them (the lead's ruling N2 on the review of A7a).
    @Test func `a time in which something may have been missed is said first, and more than one as how many`() throws {
        func notice(_ others: [BurstGrouper.Input], start: Double = 0, _ source: Coverage = .exact) throws -> String? {
            let day = try Self.day([Sessions.service("GitHub")], and: others, start: .began(Clock.at(start)))
            return Sentence.sessionNotice(day, source: source, context: Sessions.context)?.text
        }
        let night = try LedgerWords.gap(12300, 27660)
        let notRunning = "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM, so any connections made then may "
            + "not be counted."
        #expect(try notice([night]) == notRunning)
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(27660, nil))
        #expect(try notice([night, looks], .sampled)
            == "\(notRunning) Sight looks every 5 seconds, so short connections can be missed.")
        #expect(try notice([LedgerWords.gap(12300, 27660, .fellBehind)])
            == "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.")
        #expect(try notice([LedgerWords.gap(12300, 12310)])
            == "Sight may have missed connections around 3:25\u{202F}AM.")
        // A time that was only looked at, before the day was told of whole.
        let morning = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 12300))
        #expect(try notice([morning]) == "Sight looked every 5 seconds from 12:00\u{202F}AM to 3:25\u{202F}AM, "
            + "so short connections may have been missed.")
        // The page has a line for one time, and says of several how many there were.
        #expect(try notice([morning, night]) == "Sight may have missed connections 2 times in this session.")
        #expect(try notice([night, LedgerWords.gap(36000, 36600), LedgerWords.gap(37000, 37600), morning])
            == "Sight may have missed connections 4 times in this session.")
        // One from before the session began took nothing from it.
        #expect(try notice([night], start: 30000) == nil)
        // The same of a watch that was at its limit.
        let limited = try [
            Marks.gap(12300, 27600, .watchLimited, stream: .processes),
            Marks.gap(12300, 27660, .watchLimited, stream: .processes),
        ]
        #expect(try notice(limited) == "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.")
        #expect(try notice(limited, start: 30000) == nil)
        #expect(try notice(limited + [Marks.gap(36000, 36600, .watchLimited, stream: .processes)])
            == "Sight may have missed connections 2 times in this session.")
    }

    /// One function has the words of both, so that the page and Network cannot say two things of one night.
    @Test func `the line of one time is the one the day's list has`() throws {
        let others = try [
            [LedgerWords.gap(12300, 27660)], [LedgerWords.gap(12300, 27660, .switchedOff)],
            [BurstGrouper.Input.lookedOnly(Marks.looks(0, 12300))],
        ]
        for inputs in others {
            let records = try [Sessions.service("GitHub")]
            let page = try Sentence.sessionNotice(
                Self.day(records, and: inputs), source: .exact, context: Sessions.context
            )
            #expect(try LedgerWords.summary(records, and: inputs).notes.map(\.text) == [page?.text])
        }
    }

    // MARK: No connection

    @Test func `a session with no connection says so, and only as surely as Sight could see one`() throws {
        func words(_ day: LedgerDay, _ source: Coverage) -> String? {
            Sentence.noConnections(day, source: source)?.text
        }
        let gap = try LedgerWords.gap(30, 40)
        let before = AgentRun.Start.began(Clock.at(-60))
        #expect(try words(Self.day([]), .exact) == "No connections yet.")
        #expect(try words(Self.day([]), .sampled) == "Sight hasn't seen any connections.")
        #expect(try words(Self.day([], and: [gap]), .exact) == "Sight hasn't seen any connections.")
        // First seen already running, it may have connected before.
        #expect(try words(Self.day([], start: .seenSince(Clock.at(5))), .exact)
            == "Sight hasn't seen any connections.")
        // Its ledger is of today alone.
        #expect(try words(Self.day([], start: before), .exact) == "No connections yet today.")
        #expect(try words(Self.day([], start: before), .sampled) == "Sight hasn't seen any connections today.")
        #expect(try words(Self.day([Sessions.record(.notKept)]), .exact) == nil)
        #expect(try words(Self.day([Sessions.service("A")], limits: Ledgers.limits(places: 0)), .exact) == nil)
    }

    // MARK: No command

    @Test func `a lane with no command to show says why, unless Sight knows that there were none`() throws {
        func words(_ commands: Figure<Int>, _ period: SessionSummary.Period = .session) throws -> String? {
            let none = Figure(exactly: UInt64(0))
            let summary = try SessionSummary(
                subject: Sessions.claudeCode(), services: Figure(exactly: 0), newServices: Figure(exactly: 0),
                sent: none, received: none, commands: commands, period: period
            )
            return Sentence.noCommands(summary)?.text
        }
        #expect(try words(Figure(counting: 0, weakest: .sampled)) == "Sight hasn't seen any commands.")
        #expect(try words(Figure(counting: 0, weakest: .sampled), .today) == "Sight hasn't seen any commands today.")
        #expect(try words(Figure(notKnown: .notCovered)) == "Commands aren't being watched.")
        #expect(try words(Figure(exactly: 0)) == nil)
        #expect(try words(Figure(counting: 1, weakest: .sampled)) == nil)
    }

    // MARK: No name or no amount

    /// In the words of the day's own list, so that a session's page and Network say one thing alike.
    @Test func `what no source of the day can know is said once under the rows`() throws {
        func words(
            _ records: [Record],
            limits: DestinationLedger.Limits = .standard,
            knowing knowledge: DayKnowledge = .looks
        ) throws -> [String] {
            try Sentence.notSeen(Self.day(records, limits: limits), knowing: knowledge).map(\.text)
        }
        func sampled(_ address: UInt8) throws -> Record {
            try Sessions.sampled(LedgerWords.address(address, .notCovered), from: 0)
        }
        let names = "Sight can't see lookups on this Mac, so it has no names for these addresses."
        let name = "Sight can't see lookups on this Mac, so it has no name for this address."
        let amounts = "Sight can't see how much each app sends or receives."
        #expect(try words([sampled(1), sampled(2)]) == [names, amounts])
        #expect(try words([sampled(1)]) == [name, amounts])
        #expect(try words([sampled(1), sampled(2)], limits: Ledgers.limits(places: 1)) == [names, amounts])
        // This Mac needs no name.
        let mac = try Sessions.sampled(Places.thisMac(5432), from: 0)
        #expect(try words([mac]) == [amounts] && words([mac, sampled(1)]) == [name, amounts])
        #expect(try words([sampled(1), mac], limits: Ledgers.limits(thisMacPorts: 0)) == [name, amounts])
        #expect(try words([Sessions.sampled(.notKept, from: 0)]) == [amounts])
        let onlyNames = DayKnowledge(names: true, amounts: false, decisions: false)
        let onlyAmounts = DayKnowledge(names: false, amounts: true, decisions: true)
        #expect(try words([sampled(1)], knowing: onlyNames) == [amounts])
        #expect(try words([sampled(1)], knowing: onlyAmounts) == [name])
        #expect(try words([]).isEmpty)
        let day = try Ledgers.day(of: [sampled(1), sampled(2)])
        let list = LedgerSummary(day, source: .sampled, beganAtErase: false, context: Sessions.context)
        let notes = try #require(list).notes.map(\.text)
        #expect(notes.contains(names) && notes.contains(amounts))
    }

    /// The day can know, so a row without a name or an amount says so itself, and that Sight can't see any is untrue.
    @Test func `nothing is said on a day some source of which can know, whatever this session's rows have`() throws {
        let day = try Self.day([Sessions.sampled(LedgerWords.address(1, .notCovered), from: 0)])
        #expect(Sentence.notSeen(day, knowing: .everything).isEmpty)
    }
}
