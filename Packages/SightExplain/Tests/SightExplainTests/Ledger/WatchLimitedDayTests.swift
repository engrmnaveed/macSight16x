// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a day says of the times in which Sight went on looking and only its watch on short-lived programs between two
/// looks was at its limit (`StreamGap.looksWentOn`): Network, Activity and a session's page say when, and nothing that
/// the looks saw is in doubt.
struct WatchLimitedDayTests {
    static func limited(_ from: Double, _ to: Double) throws -> BurstGrouper.Input {
        try Marks.gap(from, to, .watchLimited, stream: .processes)
    }

    static let first = "Sight may have missed connections from 1:00\u{202F}AM to 1:10\u{202F}AM."

    /// The times at one, two, three and so on o'clock, ten minutes each.
    static func hours(_ count: Int) throws -> [BurstGrouper.Input] {
        try (1 ... count).map { try limited(Double($0) * 3600, Double($0) * 3600 + 600) }
    }

    // MARK: - What the ledger lists

    /// It comes again as it grows, and is one time, as long as any account of it says.
    @Test func `a time that grows is listed once, with its latest end, in whatever order it was told`() throws {
        let told = try [Self.limited(30, 40), Self.limited(30, 90), Self.limited(30, 60)]
        for inputs in [told, told.reversed()] {
            var ledger = DestinationLedger(start: Clock.start)
            for input in inputs {
                ledger.apply([input])
            }
            #expect(ledger.day.coverage.gaps.map { [$0.from, $0.to] } == [[Clock.at(30), Clock.at(90)]])
            #expect(ledger.day.coverage.gapsLeftOut == 0)
        }
    }

    @Test func `it stands among the gaps in time order, where the day or the session has a part of it`() throws {
        let inputs = try [
            Self.limited(500, 600), Marks.gap(200, 250), Self.limited(-200, -100), Self.limited(700, 800),
            Marks.gap(650, 680),
        ]
        #expect(Ledgers.day(inputs).coverage.gaps.map(\.from) == [200, 500, 650, 700].map(Clock.at))
        let life = LedgerScope.Life(start: .began(Clock.at(550)), foundGone: Clock.at(660))
        let session = try Ledgers.day(inputs, scope: LedgerScope(Sessions.claudeCode(), life: life))
        #expect(session.coverage.gaps.map(\.from) == [500, 650].map(Clock.at))
    }

    @Test func `past the most that a ledger lists, one more is counted`() throws {
        let day = try Ledgers.day(Self.hours(3) + [Marks.gap(100, 110)], limits: Ledgers.limits(gaps: 2))
        #expect(day.coverage.gaps.count == 3 && day.coverage.gapsLeftOut == 1)
    }

    /// The looks saw it before, in and after that time. A gap in the connections would leave it unknown.
    @Test func `a connection open across it still reads as connected, and no line ends at it`() throws {
        let app = try Actors.app("app-a")
        let record = try Record(app, Places.service("svc-a")).open(at: 100)
        for (gap, isOpen) in try [(Self.limited(90, 110), true), (Marks.gap(100, 110), false)] {
            let inputs = try [record.input, gap, Marks.watermark(110)]
            #expect(try Ledgers.only(Ledgers.day(inputs)).users.named.map(\.isOpenNow) == [isOpen])
            #expect(ActorsToday(inputs).actor(app)?.isOnlineNow == isOpen)
            #expect(BurstGrouper.group(inputs).allSatisfy { ($0.seal == nil) == isOpen })
        }
    }

    @Test func `with one in it a day's totals are the least there were`() throws {
        let day = try Ledgers.day(of: [Record(Actors.app("app-a"), Places.service("svc-a"))], and: [
            Self.limited(30, 40),
        ])
        #expect(day.coverage.mayHaveMissed && !day.coverage.countsEveryConnection)
    }

    // MARK: - What the pages say

    /// Each with a line of its own up to three, and more as how many: Network and Activity say the same.
    @Test(arguments: [1, 2, 3, 4, 5])
    func `the pages of a day say when, up to three times, and of more how many`(count: Int) throws {
        let lines = [
            Self.first, "Sight may have missed connections from 2:00\u{202F}AM to 2:10\u{202F}AM.",
            "Sight may have missed connections from 3:00\u{202F}AM to 3:10\u{202F}AM.",
        ]
        let expected = count > 3
            ? ["Sight may have missed connections \(count) times on this day."] : Array(lines.prefix(count))
        let network = try LedgerWords.summary([], and: Self.hours(count), source: .sampled).notes.map(\.text)
        #expect(network == expected + ["Sight looks at intervals, so short connections can be missed."])
        for depth in Depth.allCases {
            let activity = try TimelineSummaryTests.summary(of: Self.hours(count), depth: depth)
            #expect(activity.notes.map(\.text) == expected && !activity.isWhole)
        }
    }

    /// "On this day" is of the day, whatever Activity has a line for: a gap in the connections counts, and so does a
    /// stretch seen only at looks, where a source that sees every connection gave the day one too.
    @Test func `the count is of all the day's times, and the same on both pages`() throws {
        let gaps = try Self.hours(4) + [LedgerWords.gap(16000, 16100), Marks.gap(17000, 17100)]
        let looks = try [Marks.looks(20000, 21000), Marks.looks(22000, nil)].map(BurstGrouper.Input.lookedOnly)
        let exact = try Record(TimelineCoverageTests.agent(), Destinations.github())
        for (records, others, count) in [([], gaps, 6), ([], gaps + looks, 6), ([exact], gaps + looks, 7)] {
            let expected = ["Sight may have missed connections \(count) times on this day."]
            func counted(_ notes: [Sentence]) -> [String] {
                notes.map(\.text).filter { $0.contains("may have missed") }
            }
            #expect(try counted(LedgerWords.summary(records, and: others, source: .sampled).notes) == expected)
            for depth in Depth.allCases {
                let activity = try TimelineSummaryTests.summary(
                    of: records.map { try $0.input } + others, depth: depth, source: .sampled
                )
                #expect(counted(activity.notes) == expected)
            }
        }
    }

    /// Activity has a line among the others for a gap in the connections, and none for this.
    @Test func `over its lines it stands after the erase and before how far the day was read`() throws {
        let summary = try TimelineSummaryTests.summary(
            of: [Self.limited(3600, 4200), LedgerWords.gap(5000, 6000)], through: 28800, erased: 3000
        )
        #expect(summary.notes.map(\.text) == [
            "You erased the activity at 12:50\u{202F}AM, so nothing from before then is here.",
            Self.first,
            "Sight has read connections only through 8:00\u{202F}AM, so any made since then may not be counted.",
        ])
    }

    @Test func `one that lasted less than a minute says about when it was`() throws {
        #expect(try LedgerWords.summary([], and: [Self.limited(3600, 3600)], source: .exact).notes.map(\.text)
            == ["Sight may have missed connections around 1:00\u{202F}AM."])
    }

    /// "All quiet." is of now, and stands once that time is over.
    @Test func `that nothing is new is not said where one lies since`() throws {
        let since = SampleTime.at(9, 40)
        func detail(_ from: Date, _ to: Date) throws -> String? {
            let gap = StreamGap(stream: .processes, from: from, to: to, reason: .known(.watchLimited))
            let facts = try Status.facts(newestNotable: since, gaps: [#require(gap)])
            #expect(Status.lines(facts, .window).0 == "All quiet.")
            return Status.lines(facts, .window).1
        }
        #expect(try detail(SampleTime.at(9, 50), SampleTime.at(9, 55)) == nil)
        #expect(try detail(SampleTime.at(9, 30), SampleTime.at(9, 35)) == "Nothing new since 09:40.")
    }

    // MARK: - What goes by the looks

    /// An agent is busiest then: its quiet, its lane of commands and its lane of connections are what the looks saw.
    @Test func `no quiet, no lane and no count of what was seen goes by it`() throws {
        let limited = try Self.limited(650, 700)
        var ledger = ActorsLedger(dayStart: Clock.start)
        ledger.apply([limited], treatedAsBrowsers: [])
        let today = ActorsToday(ledger, connections: AgentsReading.knowsAll, at: Clock.at(3000))
        #expect(today.latestGapEnd == nil && today.processGapEnds.isEmpty)
        // It is kept for those who say when it was: a session's page, and the Now page.
        #expect(ledger.gaps.count == 1)
        #expect(try ledger.inputs(of: Sessions.claudeCode()).count == 1)

        let began = [10.0, 640, 900]
        #expect(try SessionCommandsTests.commands(began, and: [limited]) == SessionCommandsTests.commands(began))
        let records = try SessionTrafficTests.counted([(at: 600, sent: 10), (at: 660, sent: 30)])
        #expect(try SessionTrafficTests.traffic(records, and: [limited]) == SessionTrafficTests.traffic(records))
    }

    // MARK: - A stored day

    /// The page is told of it as it grows, in one book, and a page that is made anew, as after Sight has started again,
    /// says the same line.
    @Test func `a stored day says one line of it as it grows, and the same one after a restart`() async throws {
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, in: run, at: 3000)
        try day.read(run, through: 3600)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 3600)
        for end in [3900.0, 4200] {
            try await store.change { day in
                day.gaps = []
                try day.gap(3600, end, .known(.watchLimited), in: [.processes])
                try day.read(run, through: end)
            }
            try await page.read(at: end)
        }
        #expect(page.books == 1)
        #expect(page.records(of: 1).last?.end == nil && page.bursts.count == 1)
        var other = DayPage(over: store)
        try await other.read(at: 4200)
        for page in [page, other] {
            let summary = try #require(LedgerSummary(
                page.ledger(at: 4200), source: .sampled, beganAtErase: false, context: LedgerWords.context
            ))
            #expect(summary.notes.map(\.text).filter { $0.contains("may have missed") } == [Self.first])
        }
    }
}
