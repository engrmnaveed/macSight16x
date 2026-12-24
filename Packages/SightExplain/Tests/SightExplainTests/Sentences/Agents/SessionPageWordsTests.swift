// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a session's page says of the session as a whole, from its ledger: the sentence, and what stands beside its
/// titles and lanes (B7).
struct SessionPageWordsTests {
    static let frame = "B7-Agent-session-1x.dc.html"

    /// The sentence, the caption and the Network lane's total, "-" for one there is none of.
    static func words(_ summary: SessionSummary) -> [String] {
        [
            Sentence.sessionSummary(summary, depth: .glance, context: Sessions.context),
            Sentence.sessionCaption(summary, context: Sessions.context),
            Sentence.sessionNetwork(summary, context: Sessions.context),
        ].map { $0?.text ?? "-" }
    }

    static func summary(
        services: Figure<Int>,
        new: Figure<Int> = Figure(exactly: 0),
        addresses: Figure<Int> = Figure(exactly: 0)
    ) throws -> SessionSummary {
        try SessionSummarySentenceTests.summary(services: services, new: new, addresses: addresses)
    }

    // MARK: From the ledger

    @Test func `the figures are the ledger's`() throws {
        let new = try Sessions.service("New", received: 3000).with {
            $0.firstContact = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        }
        let summary = try Sessions.summary(
            [Sessions.service("GitHub", received: 1000), Sessions.record(Places.thisMac(5432)), new],
            commands: Figure(exactly: 1)
        )
        #expect(Self.words(summary) == [
            "In this session Claude Code talked to 3 services (1 new), sent 300 bytes, received 4.2 KB, "
                + "and ran 1 command.",
            "3 services, grouped by what they are",
            "3 services, 1 new",
        ])
    }

    /// The lead's ruling: a place not kept is never counted as a service, so there were at least the others.
    @Test(arguments: [Destination.notKept, .ofBrowser])
    func `a place not kept is no service, and the others are the least there were`(_ place: Destination) throws {
        let summary = try Sessions.summary([Sessions.service("A"), Sessions.service("B"), Sessions.record(place)])
        #expect(Self.words(summary) == [
            "In this session Claude Code talked to at least 2 services, sent 300 bytes, and received 600 bytes.",
            "At least 2 services, grouped by what they are",
            "At least 2 services",
        ])
    }

    @Test func `with no place kept the connections are counted, and no service is`() throws {
        let summary = try Sessions.summary([Sessions.record(.notKept), Sessions.record(.notKept)])
        #expect(Self.words(summary) == [
            "In this session Claude Code had 2 connections, sent 200 bytes, and received 400 bytes.",
            "2 connections",
            "2 connections",
        ])
    }

    @Test func `what may have been missed makes every figure the least there was`() throws {
        let summary = try Sessions.summary([Sessions.service("GitHub")], and: [LedgerWords.gap(30, 40)])
        #expect(Self.words(summary) == [
            "In this session Claude Code talked to at least 1 service, sent at least 100 bytes, "
                + "and received at least 200 bytes.",
            "At least 1 service",
            "At least 1 service",
        ])
    }

    /// It may be another program's, so what it is part of is no least amount either. The Agents list leaves the same
    /// figures out.
    @Test func `with a connection only worked out to be the session's no figure is said`() throws {
        let guessed = try Sessions.service("npm").with { $0.coverage = Record.coverage(processes: .inferred) }
        let summary = try Sessions.summary([Sessions.service("GitHub"), guessed])
        #expect(summary.sent.value == .known(200) && summary.sent.coverage == .inferred)
        #expect(Self.words(summary) == ["-", "-", "-"])
    }

    /// Places past the most a ledger lists are not told apart as services and addresses.
    @Test func `a ledger that lists only some of the places counts the least there were`() throws {
        let records = try (1 ... 4).map { try Sessions.service("S\($0)") }
        let summary = try Sessions.summary(records, limits: Ledgers.limits(places: 2))
        #expect(Self.words(summary)[1] == "At least 2 services, grouped by what they are")
    }

    @Test func `a ledger with no connection gives no figure`() throws {
        #expect(try Self.words(Sessions.summary([])) == ["-", "-", "-"])
    }

    /// The ledger counts from the day's start, so the sentence of an older session says so.
    @Test func `a session older than the day is told of today`() throws {
        func first(_ start: AgentRun.Start) throws -> String {
            let record = try Sessions.service("GitHub")
            return try Self.words(Sessions.summary([record], start: start))[0]
        }
        for start in [AgentRun.Start.began(Clock.at(-1)), .seenSince(Clock.at(0))] {
            #expect(try first(start).hasPrefix("Today in this session Claude Code talked to 1 service,"))
        }
        #expect(try first(.began(Clock.at(0))).hasPrefix("In this session Claude Code talked to 1 service,"))
        #expect(try first(.seenSince(Clock.at(1)))
            .hasPrefix("In this session Claude Code talked to at least 1 service,"))
    }

    @Test func `a ledger of anything but this session is refused`() throws {
        let claude = try Sessions.claudeCode()
        let day = try Sessions.day([Sessions.service("GitHub")])
        let other = try Actors.agent(LedgerWords.agent, session: SessionID())
        #expect(throws: InputRefusal.ledgerOfAnotherSubject) {
            try SessionSummary(day, of: other, commands: Figure(exactly: 0), knowing: .everything)
        }
        // The same session, as another account's.
        let another = try Subject(
            id: claude.id, session: claude.session, kind: claude.kind, name: claude.name, basis: claude.basis,
            account: .another
        )
        #expect(throws: InputRefusal.ledgerOfAnotherSubject) {
            try SessionSummary(day, of: another, commands: Figure(exactly: 0), knowing: .everything)
        }
        let theirs = LedgerScope(another, life: LedgerScope.Life(start: .began(Clock.at(0))))
        #expect(throws: InputRefusal.ledgerOfAnotherSubject) {
            try SessionSummary(
                Ledgers.day([], scope: theirs), of: claude, commands: Figure(exactly: 0), knowing: .everything
            )
        }
        let whole = try Ledgers.day(of: [Sessions.service("GitHub")])
        #expect(throws: InputRefusal.ledgerOfAnotherSubject) {
            try SessionSummary(whole, of: claude, commands: Figure(exactly: 0), knowing: .everything)
        }
        #expect(throws: InputRefusal.negativeCount) {
            try SessionSummary(day, of: claude, commands: Figure(exactly: -1), knowing: .everything)
        }
    }

    // MARK: A day of looks

    /// Sight saw that connections were open, and neither talk nor who opened them, so the session "was connected to"
    /// what it had, and never "connected to" it. A port of this Mac is no service, and no address the session reached.
    @Test func `on a day only looked at it was connected to addresses, and this Mac is not one of them`() throws {
        let addresses = try (1 ... 3).map { try Sessions.sampled(LedgerWords.address($0, .notCovered), from: 0) }
        let mac = try Sessions.sampled(Places.thisMac(5432), from: 0)
        let ran = Figure(counting: 212, weakest: .sampled)
        func words(_ records: [Record], _ knowledge: DayKnowledge = .looks) throws -> [String] {
            try Self.words(Sessions.summary(records, commands: ran, knowing: knowledge))
        }
        #expect(try words(addresses + [mac]) == [
            "In this session Claude Code was connected to at least 3 addresses and ran at least 212 commands.",
            "At least 3 addresses",
            "At least 3 addresses",
        ])
        #expect(try words([mac] + addresses.prefix(1))[0].contains(" was connected to at least 1 address and ran "))
        // Nothing is said of where it connected, and never that it was to no address.
        #expect(try words([mac]) == ["In this session Claude Code ran at least 212 commands.", "-", "-"])
        let unkept = try Sessions.sampled(.notKept, from: 0)
        #expect(try words([unkept])[0].contains(" had at least 1 connection and ran "))
        // Some source of the day names and counts: the guide's own words, and this Mac is a service as ever.
        #expect(try words(addresses + [mac], .everything) == [
            "In this session Claude Code talked to at least 1 service and at least 3 addresses and ran at least 212 "
                + "commands.",
            "At least 1 service and at least 3 addresses, grouped by what they are",
            "At least 1 service and at least 3 addresses",
        ])
    }

    /// By what the day can know and never by a figure: nothing here says how much was sent.
    @Test func `the verb goes by whether the day's sources count data`() throws {
        let records = try [Sessions.service("GitHub").with { $0.bytes = .unknown(.notReported) }]
        let counts = DayKnowledge(names: true, amounts: true, decisions: false)
        #expect(try Self.words(Sessions.summary(records, knowing: counts))[0]
            == "In this session Claude Code talked to 1 service.")
        let looks = DayKnowledge(names: true, amounts: false, decisions: false)
        #expect(try Self.words(Sessions.summary(records, knowing: looks))[0]
            == "In this session Claude Code was connected to 1 service.")
        let new = try Sessions.service("New").with {
            $0.firstContact = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        }
        #expect(try Self.words(Sessions.summary(records + [new], knowing: looks))[0]
            .hasPrefix("In this session Claude Code was connected to 2 services (1 new)"))
    }

    // MARK: The caption

    @Test func `the caption is the frame's, and speaks of groups only where there can be more than one`() throws {
        func caption(_ services: Figure<Int>, _ addresses: Int = 0) throws -> String? {
            try Sentence.sessionCaption(
                Self.summary(services: services, addresses: Figure(exactly: addresses)),
                context: Sessions.context
            )?.text
        }
        let fourteen = try caption(Figure(exactly: 14))
        #expect(fourteen == "14 services, grouped by what they are")
        #expect(try Frames.draws(#require(fourteen), in: Self.frame))
        #expect(try caption(Figure(exactly: 3), 2) == "3 services and 2 addresses, grouped by what they are")
        #expect(try caption(Figure(exactly: 1), 1) == "1 service and 1 address, grouped by what they are")
        #expect(try caption(Figure(exactly: 1)) == "1 service")
        #expect(try caption(Figure(exactly: 0), 2) == "2 addresses")
        #expect(try caption(Figure(exactly: 0)) == "0 services")
        #expect(try caption(Figure(notKnown: .notReported)) == nil)
    }

    // MARK: The lanes

    @Test func `the lanes' totals are the frame's`() throws {
        let summary = try SessionSummarySentenceTests.summary()
        let totals = [
            Sentence.sessionCommands(summary, context: Sessions.context),
            Sentence.sessionNetwork(summary, context: Sessions.context),
            Sentence.sensitiveReads(Figure(exactly: 1), context: Sessions.context),
        ].map { $0?.text }
        #expect(totals == ["212 commands", "14 services, 2 new", "1 sensitive read"])
        for total in totals {
            #expect(try Frames.draws(#require(total), in: Self.frame))
        }
    }

    @Test func `a lane's total is singular, the least, or not said, as its count is`() throws {
        func words(_ count: Figure<Int>) throws -> [String?] {
            try [
                Sentence.sessionCommands(
                    SessionSummarySentenceTests.summary(commands: count),
                    context: Sessions.context
                ),
                Sentence.sensitiveReads(count, context: Sessions.context),
            ].map { $0?.text }
        }
        #expect(try words(Figure(exactly: 1)) == ["1 command", "1 sensitive read"])
        #expect(try words(Figure(exactly: 0)) == ["0 commands", "0 sensitive reads"])
        #expect(try words(Figure(counting: 3, weakest: .sampled))
            == ["At least 3 commands", "At least 3 sensitive reads"])
        #expect(try words(Figure(counting: 1, weakest: .sampled))
            == ["At least 1 command", "At least 1 sensitive read"])
        #expect(try words(Figure(counting: 0, weakest: .sampled)) == [nil, nil])
        #expect(try words(Figure(counting: 3, weakest: .inferred)) == [nil, nil])
        #expect(try words(Figure(notKnown: .notCovered)) == [nil, nil])
    }

    @Test func `a lane that was not watched says so`() {
        #expect(Sentence.commandsNotWatched.text == "Commands aren't being watched.")
        #expect(Sentence.connectionsNotWatched.text == "Connections aren't being watched.")
        #expect(Sentence.filesNotWatched.text == "Sight isn't watching files.")
    }

    /// The sentence's own keys are the copy guide's session summary's, but for the four this page needed, which
    /// `docs/engineering/views.md` §14.9 lists among its proposals.
    @Test func `the words the sentence gained are listed as proposals`() throws {
        let section = try AgentsWordsSourceTests.section()
        let all = [
            SummaryKey.today.text("Claude Code", "talked to 14 services"),
            SummaryKey.talkedTo.text("2 addresses"),
            SummaryKey.connectedTo.text("at least 16 addresses"),
            SummaryKey.had.text("8 connections"),
        ]
        for words in all {
            #expect(section.contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
        }
    }

    // MARK: The time

    @Test func `the time a timeline shows says its day only when it is not today`() throws {
        let now = SampleTime.now
        func span(_ start: Date, _ end: Date? = nil) -> String? {
            Sentence.timelineSpan(from: start, to: end, now: now, context: Sessions.context)?.text
        }
        let start = SampleTime.at(9, 12)
        let clock = Sessions.context.formatter.clockTime
        let day: TimeInterval = 86400
        #expect(span(start) == "\(clock(start)) to now")
        #expect(span(start, SampleTime.at(9, 40)) == "\(clock(start)) to \(clock(SampleTime.at(9, 40)))")
        let guides = Sentence.timelineSpan(from: start, to: nil, now: now, context: Formats24.context)
        #expect(guides?.text == "09:12 to now")
        #expect(try Frames.text(Self.frame).contains(">09:12 to now · "))
        #expect(span(start - day) == "Yesterday at \(clock(start)) to now")
        #expect(span(start - day, now) == "Yesterday at \(clock(start)) to today at \(clock(now))")
        #expect(span(start - day, now - day) == "Yesterday at \(clock(start)) to \(clock(now))")
        #expect(span(start - 2 * day, now - day)
            == "Dec 7 at \(clock(start)) to yesterday at \(clock(now))")
        #expect(span(Date(timeIntervalSince1970: .infinity)) == nil)
        #expect(span(start, Date(timeIntervalSince1970: .infinity)) == nil)
    }

    /// A clock set back can give a start that is still to come.
    @Test func `a time that would run backwards is not said`() {
        let now = SampleTime.now
        func span(_ start: Date, _ end: Date? = nil) -> String? {
            Sentence.timelineSpan(from: start, to: end, now: now, context: Formats24.context)?.text
        }
        #expect(span(now + 60) == nil && span(now, now - 60) == nil && span(now + 60, now) == nil)
        #expect(span(now + 60, now + 120) == nil)
        #expect(span(now) == "10:02 to now" && span(now - 60, now - 60) == "10:01 to 10:01")
    }
}
