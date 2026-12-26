// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the Agents list and a session's page say while the connections were read less far than now: "at least" before
/// every figure, for the same times, and each the line that says why (hard rule 12; views.md §14.9, §15.1).
struct AgentsReadThroughTests {
    /// 09:12, when the session of these tests began, and 10:02, when it is read, in seconds from midnight.
    static let began = 33120.0
    static let now = 36120.0

    static let notRead = "Sight hasn't read the latest connections, so some may not be counted."

    /// The line of connections read only through a time.
    static func through(_ time: String) -> String {
        "Sight has read connections only through \(time), so any made since then may not be counted."
    }

    /// A session as its row in the list says it, in both of the list's forms, and as its page does, each with its line.
    struct Told: Equatable {
        var row: String?
        var crowded: String?
        var page: [String]
        var rowLine: String?
        var pageLine: String?

        /// Claude Code's session of two services, with every connection read or not.
        static func whole() -> Told {
            Told(
                row: "2 services · sent 200 bytes",
                crowded: "sent 200 bytes",
                page: [
                    "In this session Claude Code talked to 2 services, sent 200 bytes, and received 400 bytes.",
                    "2 services, grouped by what they are", "2 services",
                ]
            )
        }

        static func atLeast(_ line: String) -> Told {
            Told(
                row: "At least 2 services · sent at least 200 bytes",
                crowded: "sent at least 200 bytes",
                page: [
                    "In this session Claude Code talked to at least 2 services, sent at least 200 bytes, "
                        + "and received at least 400 bytes.",
                    "At least 2 services, grouped by what they are", "At least 2 services",
                ],
                rowLine: line,
                pageLine: line
            )
        }
    }

    /// The session of a source that has read its connections `through` a moment and says nothing more, or has never
    /// read any, on a day that began at `dayStart`, read at `now`.
    static func told(
        through: Double?,
        at now: Double = now,
        began: Double = began,
        dayStart: Double = 0
    ) throws -> Told {
        let known = try Record.contact(forActor: .known(false), forMac: .known(false))
        let records = try ["GitHub", "npm"].map { name in
            try Sessions.service(name).with {
                ($0.firstSeen, $0.end, $0.firstContact) = (began + 1, began + 2, known)
            }.input
        }
        let inputs = records + (through.map { [Marks.watermark($0)] } ?? [])
        let subject = try Sessions.claudeCode()
        let life = LedgerScope.Life(start: .began(Clock.at(began)))
        let day = Ledgers.day(inputs, start: dayStart, scope: LedgerScope(subject, life: life), at: now)
        let today = ActorsToday(inputs, dayStart: Clock.at(dayStart), at: Clock.at(now))
        let totals = try #require(today.totals(of: subject, during: life))
        let context = Sessions.context
        return try Told(
            row: Sentence.serviceTotals(totals, context: context)?.text,
            crowded: Sentence.sentToday(totals, context: context)?.text,
            page: SessionPageWordsTests.words(
                SessionSummary(day, of: subject, commands: Figure(notKnown: .notCovered), knowing: .everything)
            ),
            rowLine: Sentence.connectionsBehind(today, context: context)?.text,
            pageLine: Sentence.connectionsBehind(day, context: context)?.text
        )
    }

    @Test(arguments: [0.0, 60, 65, 119, 120])
    func `read up to two minutes less far, the row and the page are whole and have no line`(unread: Double) throws {
        #expect(try Self.told(through: Self.now - unread) == .whole())
    }

    @Test(arguments: [(121.0, "9:59\u{202F}AM"), (2880, "9:14\u{202F}AM"), (7320, "8:00\u{202F}AM")])
    func `read less far than that, both say at least and through when`(unread: Double, time: String) throws {
        #expect(try Self.told(through: Self.now - unread) == .atLeast(Self.through(time)))
    }

    @Test func `never read, both say at least and that the latest were not read`() throws {
        #expect(try Self.told(through: nil) == .atLeast(Self.notRead))
    }

    /// Of a time before the day the page says nothing, also not that it was read then.
    @Test func `read only through a time before the day began, neither says when`() throws {
        let erased = 32400.0
        for through in [erased - 7200, erased - 1, erased] {
            #expect(try Self.told(through: through, dayStart: erased) == .atLeast(Self.notRead))
        }
        #expect(try Self.told(through: erased + 60, dayStart: erased) == .atLeast(Self.through("9:01\u{202F}AM")))
    }

    /// Under the rows and the newest lines of the Now page: what bears on them, in the order a session's page has it.
    @Test func `the Now page says how far was read, that Sight only looks, or both in this order`() throws {
        let looks = "Sight looks every 5 seconds, so short connections can be missed."
        var coverage = TimelineCoverage()
        #expect(coverage.looking(source: nil, context: Sessions.context) == nil)
        try coverage.count(Marks.looks(0, nil))
        let looking = try #require(coverage.looking(source: nil, context: Sessions.context))
        #expect(looking.text == looks)
        let behind = Self.through("9:14\u{202F}AM")
        for (unread, line) in [(0.0, nil), (2880, behind)] {
            let today = ActorsToday(
                [Marks.watermark(Self.now - unread)], dayStart: Clock.start, at: Clock.at(Self.now)
            )
            let agents = Sentence.connectionsBehind(today, context: Sessions.context)
            func notice(_ looking: Sentence?) -> String? {
                Sentence.nowNotice(agents, looking: looking)?.text
            }
            #expect(notice(nil) == line)
            #expect(notice(looking) == (line.map { "\($0) \(looks)" } ?? looks))
        }
    }

    /// The first minutes of a day go by the same limit: a stream read a little before midnight is not behind.
    @Test func `just after midnight, a stream read until just before it is not behind`() throws {
        for (unread, expected) in [(119.0, Told.whole()), (120, .whole()), (121, .atLeast(Self.notRead))] {
            #expect(try Self.told(through: 100 - unread, at: 100, began: 10) == expected, "\(unread) seconds")
        }
    }

    /// The rows of everything else are of the whole day, and each goes by the same rule and has the same line. How many
    /// apps are online now is of this moment, which was not read, so then it is not said at all.
    @Test func `the Apps row, its apps and macOS say at least too, and how many are online is not said behind`(
    ) throws {
        let app = try Actors.app("app-a")
        let system = try Subjects.system()
        let inputs = try [
            Flow.ended(app, Places.service("svc-a"), from: 0, to: 1),
            Flow.ended(system, Places.service("svc-b"), from: 0, to: 1),
            Marks.watermark(1000),
        ]
        let context = AgentsWords.context
        func said(at moment: Double) throws -> [String?] {
            let today = ActorsToday(inputs, dayStart: Clock.start, at: Clock.at(moment))
            let apps = try #require(today.appsSummary)
            return try [
                Sentence.appsTitle(apps, context: context).text, Sentence.appsTotals(apps, context: context)?.text,
                Sentence.appDetail(#require(today.actor(app)), context: context).text,
                Sentence.macOSTotals(#require(today.macOS), context: context)?.text,
            ]
        }
        #expect(try said(at: 1120) == [
            "Apps (1)", "0 online now · 1 service · sent 100 bytes", "1 service · sent 100 bytes",
            "1 service · sent 100 bytes",
        ])
        #expect(try said(at: 1121) == [
            "Apps (at least 1)", "At least 1 service · sent at least 100 bytes",
            "At least 1 service · sent at least 100 bytes", "At least 1 service · sent at least 100 bytes",
        ])
    }

    /// A page speaks of its session's time alone: of one found gone before what was read, nothing is left to read, and
    /// the list, which is of the whole day, is behind all the same.
    @Test func `the page of a session found gone has a line only where its own time was not read`() throws {
        let subject = try Sessions.claudeCode()
        let input = try Sessions.service("GitHub").with { ($0.firstSeen, $0.end) = (100, 200) }.input
        for (gone, hasLine) in [(1000.0, false), (1120, false), (1121, true)] {
            let life = LedgerScope.Life(start: .began(Clock.at(100)), foundGone: Clock.at(gone))
            let inputs = [input, Marks.watermark(1000)]
            let day = Ledgers.day(inputs, scope: LedgerScope(subject, life: life), at: 7200)
            #expect((Sentence.connectionsBehind(day, context: Sessions.context) != nil) == hasLine, "gone at \(gone)")
            let today = ActorsToday(inputs, dayStart: Clock.start, at: Clock.at(7200))
            #expect((today.totals(of: subject, during: life)?.sent.exact == nil) == hasLine)
            #expect(Sentence.connectionsBehind(today, context: Sessions.context) != nil)
        }
    }
}
