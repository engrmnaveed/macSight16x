// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The day's sentences (B9, F4), in every state of what Sight could see: a whole day may say "today" and "nothing
/// yet", and any other says what Sight saw and what it may have missed (ruling Q7 on M2-13).
struct LedgerSummaryTests {
    /// `count` services the agent reached.
    static func services(_ count: Int) throws -> [Record] {
        try (0 ..< count).map { try Record(LedgerWords.claudeCode(), Places.service("svc-\($0)")) }
    }

    static func stopped(_ destination: Destination, hold: HoldFacts.Outcome? = nil) throws -> Record {
        try Record(LedgerWords.claudeCode(), destination).with {
            $0.verdict = .stop
            $0.hold = hold.map { HoldFacts(id: HoldID(), attempted: .known(1), outcome: $0) }
        }
    }

    // MARK: A whole day

    @Test func `a whole day says how many services, and one is said so far`() throws {
        let many = try LedgerWords.summary(Self.services(41))
        #expect(many.headline?.text == "Today this Mac talked to 41 services.")
        #expect(many.notes.isEmpty && many.stopped == nil && many.closing == nil)
        let one = try LedgerWords.summary(Self.services(1))
        #expect(one.headline?.text == "This Mac has talked to 1 service so far.")
        #expect(one.closing?.text == "More appear as apps and agents go online.")
        let thousands = try LedgerWords.summary(Self.services(1204))
        #expect(thousands.headline?.text == "Today this Mac talked to 1,204 services.")
    }

    @Test func `places with no name are addresses when all of them are, and services beside one that has a name`(
    ) throws {
        let addresses = try (1 ... 3).map { try Record(LedgerWords.claudeCode(), LedgerWords.address($0)) }
        #expect(try LedgerWords.summary(addresses).headline?.text == "Today this Mac talked to 3 addresses.")
        #expect(try LedgerWords.summary([addresses[0]]).headline?.text == "This Mac has talked to 1 address so far.")
        let mixed = try addresses + [Record(LedgerWords.claudeCode(), Places.host("files.drop.example"))]
        #expect(try LedgerWords.summary(mixed).headline?.text == "Today this Mac talked to 4 services.")
    }

    // MARK: What was stopped

    @Test func `only places Sight does not recognize are counted as stopped, by their row's word`() throws {
        let one = try [
            Self.stopped(LedgerWords.address(42)), Self.stopped(Places.service("svc-a")),
            Self.stopped(Places.thisMac(5432)),
        ]
        #expect(try LedgerWords.summary(one).stopped?.text == "1 address Sight doesn't recognize was stopped.")
        let two = try one + [Self.stopped(Places.host("files.drop.example"), hold: .keptStoppedByYou)]
        #expect(try LedgerWords.summary(two).stopped?.text == "2 addresses Sight doesn't recognize were stopped.")
        let held = try Self.stopped(LedgerWords.address(43)).open(at: 20).with {
            $0.verdict = .hold
            $0.hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting)
        }
        #expect(try LedgerWords.summary([held]).stopped == nil)
    }

    /// What was stopped in a time Sight missed is not in the ledger, so by the one rule the count is a least.
    @Test func `the count of what was stopped is at least wherever something may have been missed`() throws {
        let one = try [Self.stopped(LedgerWords.address(42))]
        let two = try one + [Self.stopped(Places.host("files.drop.example"))]
        for reason in Marks.reasons {
            let (gap, isLeast) = try (Marks.gap(3600, 7200, because: reason), Marks.mayHaveMissed(reason))
            #expect(
                try LedgerWords.summary(one, and: [gap]).stopped?.text
                    == "\(isLeast ? "At least 1" : "1") address Sight doesn't recognize was stopped.",
                "\(reason)"
            )
            #expect(
                try LedgerWords.summary(two, and: [gap]).stopped?.text
                    == "\(isLeast ? "At least 2" : "2") addresses Sight doesn't recognize were stopped.",
                "\(reason)"
            )
        }
        let past = try LedgerWords.summary(
            one + [Self.services(1)[0].open(at: 12)],
            limits: Ledgers.limits(openConnections: 0)
        )
        #expect(past.stopped?.text == "At least 1 address Sight doesn't recognize was stopped.")
    }

    // MARK: What may have been missed

    struct Gap: Sendable {
        let from: Double
        let to: Double
        let reason: Observed<GapReason>

        init(_ from: Double, _ to: Double, _ reason: GapReason = .notRunning) {
            self.init(from, to, because: .known(reason))
        }

        init(_ from: Double, _ to: Double, because reason: Observed<GapReason>) {
            self.from = from
            self.to = to
            self.reason = reason
        }
    }

    struct Missed: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var gaps: [Gap] = []
        var existence: Coverage = .exact
        var processes: Coverage = .exact
        var interval: Duration?
        let notes: [String]
    }

    /// The day begins at midnight of `Clock.start`; the formatter writes a narrow space before the day period.
    static let missed = [
        Missed(
            testDescription: "Sight was not running",
            gaps: [Gap(3600, 7200)],
            notes: ["Sight wasn't running from 1:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then "
                + "may not be counted."]
        ),
        Missed(
            testDescription: "it stopped observing for another reason",
            gaps: [Gap(3600, 7200, .fellBehind), Gap(7200, 9000, .switchedOff), Gap(9000, 10800, .sourceFailed)],
            notes: [
                "Sight may have missed connections from 1:00\u{202F}AM to 2:00\u{202F}AM.",
                "Sight may have missed connections from 2:00\u{202F}AM to 2:30\u{202F}AM.",
                "Sight may have missed connections from 2:30\u{202F}AM to 3:00\u{202F}AM.",
            ]
        ),
        Missed(
            testDescription: "a start that was held up: it was not running, and then not looking yet",
            gaps: [Gap(3600, 7200), Gap(7200, 7440, .notLooking)],
            notes: [
                "Sight wasn't running from 1:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then "
                    + "may not be counted.",
                "Sight wasn't looking from 2:00\u{202F}AM to 2:04\u{202F}AM, so any connections made then "
                    + "may not be counted.",
            ]
        ),
        Missed(
            testDescription: "it stopped observing, and why is not known",
            gaps: [Gap(3600, 7200, because: .unknown(.notReported)), Gap(9000, 10800, because: .unknown(.notCovered))],
            notes: [
                "Sight wasn't looking from 1:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then "
                    + "may not be counted.",
                "Sight wasn't looking from 2:30\u{202F}AM to 3:00\u{202F}AM, so any connections made then "
                    + "may not be counted.",
            ]
        ),
        Missed(
            testDescription: "within a minute",
            gaps: [
                Gap(3601, 3620), Gap(7201, 7202, .fellBehind), Gap(10801, 10820, because: .unknown(.notReported)),
            ],
            notes: [
                "Sight may have missed connections around 1:00\u{202F}AM.",
                "Sight may have missed connections around 2:00\u{202F}AM.",
                "Sight may have missed connections around 3:00\u{202F}AM.",
            ]
        ),
        Missed(
            testDescription: "from before the day began",
            gaps: [Gap(-90000, 7200)],
            notes: ["Sight wasn't running from 12:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then "
                + "may not be counted."]
        ),
        Missed(
            testDescription: "from before the day began, and why is not known",
            gaps: [Gap(-90000, 7200, because: .unknown(.notReported))],
            notes: ["Sight wasn't looking from 12:00\u{202F}AM to 2:00\u{202F}AM, so any connections made then "
                + "may not be counted."]
        ),
        Missed(
            testDescription: "more times than are listed",
            gaps: (1 ... 3).map { Gap(Double($0) * 3600, Double($0) * 3600 + 600) }
                + [Gap(14400, 15000, because: .unknown(.notReported))],
            notes: ["Sight may have missed connections 4 times on this day."]
        ),
        Missed(
            testDescription: "a look every five seconds",
            existence: .sampled, interval: .seconds(5),
            notes: ["Sight looks every 5 seconds, so short connections can be missed."]
        ),
        Missed(
            testDescription: "whose a connection was is not always told",
            processes: .inferred,
            notes: []
        ),
    ]

    @Test(arguments: missed)
    func `a day in which something may have been missed says what Sight saw, and what may be missing`(
        _ missed: Missed
    ) throws {
        let records = try Self.services(2).map { record in
            record.with {
                $0.firstSeen = 11000
                $0.end = 11001
                $0.interval = missed.interval
                $0.coverage = Record.coverage(existence: missed.existence, processes: missed.processes)
            }
        }
        let gaps = try missed.gaps.map { try Marks.gap($0.from, $0.to, because: $0.reason) }
        let summary = try LedgerWords.summary(records, and: gaps)
        #expect(summary.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(summary.notes.map(\.text) == missed.notes)
        #expect(summary.closing == nil)
    }

    /// "Wasn't running" is a reason like any other: it is said where it is known, and nowhere else.
    @Test(arguments: Marks.reasons)
    func `only a gap known to be one in which Sight wasn't running says so`(_ reason: Observed<GapReason>) throws {
        let notes = try LedgerWords.summary(Self.services(2), and: [Marks.gap(3600, 7200, because: reason)]).notes
        let note = try #require(notes.first?.text)
        #expect(notes.count == 1)
        #expect(note.contains("running") == (reason == .known(.notRunning)), "\(note)")
        #expect(note.contains("looking") == (!reason.isKnown || reason == .known(.notLooking)), "\(note)")
    }

    /// A line for each gap the ledger lists would say that there were no others.
    @Test func `gaps the ledger only counted are counted with those it lists`() throws {
        let gaps = try [LedgerWords.gap(3600, 7200), LedgerWords.gap(10800, 14400)]
        let summary = try LedgerWords.summary(Self.services(2), and: gaps, limits: Ledgers.limits(gaps: 1))
        #expect(summary.notes.map(\.text) == ["Sight may have missed connections 2 times on this day."])
    }

    @Test func `one place of a day something may be missing from is not said to be all so far`() throws {
        let summary = try LedgerWords.summary(Self.services(1), and: [LedgerWords.gap(100, 5000)])
        #expect(summary.headline?.text == "Sight saw this Mac talk to 1 service today.")
        #expect(summary.closing == nil)
    }

    @Test func `connections past those Sight can follow are said`() throws {
        let records = try Self.services(2) + [Self.services(1)[0].open(at: 12)]
        let summary = try LedgerWords.summary(records, limits: Ledgers.limits(openConnections: 0))
        #expect(summary.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(summary.notes.map(\.text)
            == ["More connections were open at once than Sight can follow, so some may not be counted yet."])
    }

    /// The line on names speaks of the whole list, so it is not said where some of the day's connections had them.
    @Test func `names that were missing in a part of the day alone are not said to be missing`() throws {
        let coverages: [Coverage] = [.exact, .unavailable]
        let records = try zip(Self.services(2), coverages).map { record, names in
            record.with { $0.coverage = Record.coverage(names: names) }
        }
        let summary = try LedgerWords.summary(records)
        #expect(summary.headline?.text == "Today this Mac talked to 2 services.")
        #expect(summary.notes.isEmpty)
    }

    /// Where no interval is given, none is made up.
    @Test func `a source that looks at intervals that are not known says so`() throws {
        let summary = try LedgerWords.summary([], source: .sampled)
        #expect(summary.notes.map(\.text) == ["Sight looks at intervals, so short connections can be missed."])
    }
}

extension LedgerSummaryTests {
    // MARK: Nothing

    /// "Nothing yet." only when the system would have told of every connection, all day.
    @Test func `an empty day says nothing yet only when nothing can have been missed`() throws {
        let whole = try LedgerWords.summary([], source: .exact)
        #expect(whole.headline?.text == "Nothing yet.")
        #expect(whole.closing?.text == "Destinations appear here as soon as something on your Mac goes online.")
        #expect(whole.notes.isEmpty && whole.stopped == nil)

        let gap = try LedgerWords.summary([], and: [LedgerWords.gap(3600, 7200)], source: .exact)
        #expect(gap.headline?.text == "Sight has seen nothing go online today.")
        #expect(gap.closing == nil && gap.notes.count == 1)

        for source in [Coverage.sampled, .inferred] {
            let some = try LedgerWords.summary([], source: source)
            #expect(some.headline?.text == "Sight has seen nothing go online today.")
            #expect(some.closing == nil)
        }
    }

    /// No source, or one that sees no connection: the page says its state, and this says nothing.
    @Test(arguments: [nil, Coverage.unavailable])
    func `with nothing that sees connections, an empty day has no sentence`(_ source: Coverage?) throws {
        let summary = try LedgerWords.summary([], and: [LedgerWords.gap(3600, 7200)], source: source)
        #expect(summary.headline == nil && summary.closing == nil && summary.stopped == nil && summary.notes.isEmpty)
    }

    // MARK: Too many to list

    @Test func `places past those listed are counted with them, at least when they were not all told apart`() throws {
        let records = try Self.services(9)
        let all = try LedgerWords.summary(records, limits: Ledgers.limits(places: 2))
        #expect(all.headline?.text == "Today this Mac talked to 9 services.")
        let some = try LedgerWords.summary(records, limits: Ledgers.limits(places: 2, countedPlaces: 3))
        #expect(some.headline?.text == "Today this Mac talked to at least 5 services.")
        let hosts = try Self.services(1) + (1 ... 3).map {
            try Self.stopped(Places.host("host-\($0).example"))
        }
        let stopped = try LedgerWords.summary(hosts, limits: Ledgers.limits(places: 3))
        #expect(stopped.stopped?.text == "At least 2 addresses Sight doesn't recognize were stopped.")
    }

    @Test func `one actor's or one session's ledger has no sentence of the day`() throws {
        let subject = try LedgerWords.claudeCode()
        let life = LedgerScope.Life(start: .began(Clock.at(0)))
        for scope in [LedgerScope(subject, life: life), .actor(subject.id, account: .person)] {
            let day = try Ledgers.day(of: Self.services(2), scope: scope)
            for beganAtErase in [false, true] {
                let summary = LedgerSummary(
                    day, source: .exact, beganAtErase: beganAtErase, context: LedgerWords.context
                )
                #expect(summary == nil)
            }
        }
    }
}
