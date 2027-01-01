// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the Now page takes of Activity's day (views.md §16.5): under "Since you last looked" what was first seen since
/// then and nothing else, joined and worded as Activity does, and with nothing newer Activity's newest lines as they
/// are.
@Suite(.hangCeiling)
@MainActor
struct NowActivityTests {
    typealias Demo = ActivityDemoTests
    typealias Clock = ActivityFeedTests.Clock

    /// A line as a person reads it.
    struct Said: Equatable, CustomStringConvertible {
        let time: String
        let words: String

        init(_ time: String, _ words: String) {
            self.time = time
            self.words = words
        }

        init(line: ActivityLine) {
            self.init(Demo.formatter.clockTime(line.time), line.spoken)
        }

        init(_ entry: ActivityEntry) {
            switch entry {
            case let .line(line): self.init(line: line)
            case let .gap(gap): self.init(Demo.formatter.clockTime(gap.time), gap.text)
            }
        }

        var description: String {
            "\(time) \(words)"
        }
    }

    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        AgentsDay.at(hour, minute, second)
    }

    /// A feed of a day given as it is, whatever moment it is asked at, but for how far it was read.
    static func feed(_ inputs: [BurstGrouper.Input], _ clock: Clock = Clock(AgentsDay.now)) -> ActivityFeed {
        .of(
            .changes { inputs + [.watermark(DemoActivity.watermark(at: $0))] },
            context: Demo.context, now: { clock.now }
        )
    }

    /// A feed of the sample day with its events, as an observer sees it.
    static func feed(seenBy observer: DemoObserver, _ clock: Clock = Clock(AgentsDay.now)) throws -> ActivityFeed {
        let activity = try Demo.activity(seenBy: observer)
        return .of(
            .sampleDay(activity), sensitiveReads: { activity.sensitiveReads(through: $0) },
            context: Demo.context, now: { clock.now }
        )
    }

    /// The lines since a look are told the day by `source`, or with none given by the feed's own, which here gives a
    /// day to any that ask.
    static func newest(
        _ feed: ActivityFeed, at moment: Date = AgentsDay.now, lastLook: Date?,
        since source: DaySource? = nil
    ) async throws -> NowActivity {
        let own = try #require(await feed.wording?.source)
        return try #require(
            await feed.newestLines(through: moment, lastLook: lastLook, since: source ?? own, clock: .held())
        )
    }

    static func said(_ lines: NowLines?) -> [Said] {
        lines?.entries.map(Said.init) ?? []
    }

    /// A connection of looks to an address of its own, first seen at a minute of the hour after nine and gone.
    static func seen(_ place: UInt8, by subject: Subject, from first: Date, until last: Date?) throws
        -> BurstGrouper.Input
    {
        try NetworkProgramsTests.connection(
            by: subject, to: NetworkProgramsTests.address(place), from: first, until: last
        )
    }

    // MARK: What is newer

    /// One line stands for 13 addresses, 11 of them from before the look. Whole, it would say 11 too many at a time
    /// before the look, and left out it would tell nothing of the two.
    @Test func `a line of what came since the look counts that alone, from the first of it`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let inputs = try (0 ..< 13).map { place in
            let first = place < 11 ? Self.at(9, 5 + place) : Self.at(9, 20 + place, 7)
            return try Self.seen(UInt8(place + 1), by: agent, from: first, until: first.addingTimeInterval(60))
        }
        let feed = Self.feed(inputs)
        let whole = try await ActivitySampledDayTests.read(feed)
        #expect(whole.lines.map(\.spoken) == ["Claude Code was connected to 13 addresses."])

        let since = try await Self.newest(feed, lastLook: Self.at(9, 30))
        #expect(since.lines?.heading == .sinceYouLooked)
        #expect(Self.said(since.lines) == [Said("09:31", "Claude Code was connected to 2 addresses.")])
        #expect(since.lines?.entries.first?.time == Self.at(9, 31, 7))

        // With nothing newer, Activity's own line as it is.
        let earlier = try await Self.newest(feed, lastLook: Self.at(9, 33))
        #expect(earlier.lines?.heading == .earlierToday)
        #expect(earlier.lines?.entries.compactMap(\.line) == whole.lines)
    }

    /// A line of the very moment of the look was on the page.
    @Test func `a connection first seen at the look is not newer than it`() async throws {
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let feed = try Self.feed([
            Self.seen(1, by: agent, from: Self.at(9, 30), until: Self.at(9, 31)),
            Self.seen(2, by: agent, from: Self.at(9, 30, 5), until: Self.at(9, 31)),
        ])
        let atFirst = try await Self.newest(feed, lastLook: Self.at(9, 30))
        #expect(atFirst.lines?.entries.count == 1 && atFirst.lines?.entries.first?.time == Self.at(9, 30, 5))
        let past = try await Self.newest(feed, lastLook: Self.at(9, 30, 5))
        #expect(past.lines?.heading == .earlierToday)
    }

    /// One minute after another somebody looks, and is back after 2, 5 and 15 minutes: every connection first seen in
    /// between has a line under the heading, in the words that Activity's own functions give for those connections, and
    /// no line has a time or a connection from before the look.
    @Test(arguments: DemoObserver.allCases)
    func `every connection made after a look is in a line of what came since`(_ observer: DemoObserver) async throws {
        let activity = try Demo.activity(seenBy: observer)
        let feed = try Self.feed(seenBy: observer)
        var connections = 0
        for minute in stride(from: 8 * 60, to: 10 * 60, by: 7) {
            let look = Self.at(0, minute)
            for back in [2, 5, 15] where look.addingTimeInterval(TimeInterval(back * 60)) <= AgentsDay.now {
                let moment = look.addingTimeInterval(TimeInterval(back * 60))
                let since = Since(look, activity.inputs(through: moment))
                connections += since.connections
                #expect(since.bursts.reduce(0) { $0 + $1.connections + $1.untracked } == since.connections)
                #expect(Set(since.lines.flatMap(\.bursts)) == Set(since.bursts.map(\.id)), "each in a line")
                #expect(since.lines.allSatisfy { $0.time > look })

                let newest = try await Self.newest(feed, at: moment, lastLook: look)
                let events = activity.sessionStarts(through: moment).map(\.start)
                    + activity.sensitiveReads(through: moment).map(\.time)
                let shown = newest.lines?.entries.compactMap(\.line) ?? []
                guard since.connections > 0 || events.contains(where: { $0 > look }) else {
                    #expect(newest.lines?.heading == .earlierToday)
                    continue
                }
                #expect(newest.lines?.heading == .sinceYouLooked)
                let times = (since.lines.map(\.time) + events.filter { $0 > look }).sorted(by: >)
                #expect(shown.map(\.time) == Array(times.prefix(NowLines.maximumLines)))
                let words = Set(since.lines.map { $0.sentence.reading(.plain).text })
                let connected = shown.filter { !events.contains($0.time) }
                #expect(connected.allSatisfy { words.contains($0.spoken) })
            }
        }
        #expect(connections > 300, "the day has something to miss")
    }

    /// What Activity's own functions make of the connections first seen after a look, and of no other.
    struct Since {
        let connections: Int
        let bursts: [Burst]
        let lines: [ConnectionLine]

        init(_ look: Date, _ inputs: [BurstGrouper.Input]) {
            var made: Set<ConnectionID> = []
            var coverage = TimelineCoverage()
            var watermark: Watermark?
            for input in inputs {
                switch input {
                case let .connection(connection):
                    coverage.count(connection)
                    if connection.firstSeen > look {
                        made.insert(connection.id)
                    }
                case let .watermark(mark): watermark = mark
                case .gap, .lookedOnly: break
                }
            }
            var since = ActivityWording.Connections(firstSeenAfter: look, context: Demo.context)
            since.apply(inputs)
            connections = made.count
            bursts = since.bursts
            lines = watermark.map {
                ConnectionTimeline.lines(
                    of: since.bursts, at: $0, depth: .glance, context: Demo.context, verb: coverage.verb
                )
            } ?? []
        }
    }

    /// A day of looks says "is connected to", and a day whose sources count what a connection carries "is talking to".
    /// What came since the look can be all of looks, on a day that is not.
    @Test func `what came since the look takes the verb of the whole day`() async throws {
        let (agent, late) = try (LookedDay.subject("Codex", isAgent: true), Self.at(9, 58))
        let looked = try Self.seen(1, by: agent, from: late, until: nil)
        let counted = try AgentsDay.connections { $0.kind == .app }.filter { input in
            if case let .connection(connection) = input {
                connection.lastSeen < Self.at(9, 55)
            } else {
                false
            }
        }
        #expect(!counted.isEmpty)
        for (inputs, words) in [([looked], "Codex is connected to"), (counted + [looked], "Codex is talking to")] {
            let newest = try await Self.newest(Self.feed(inputs), lastLook: Self.at(9, 55))
            #expect(newest.lines?.heading == .sinceYouLooked)
            #expect(Self.said(newest.lines).map { $0.words.hasPrefix(words) } == [true])
        }
    }

    @Test func `a replacement at the same location keeps its observed name since the last look`() async throws {
        let signed = try InsideDay.app("Cursor", isRegistered: true)
        let replacement = try Subject(
            id: signed.id, session: nil, kind: .app, name: .observed(ObservedString("Cursor")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
        let first = try Self.seen(1, by: signed, from: Self.at(9, 10), until: Self.at(9, 20))
        let second = try NetworkProgramsTests.connection(
            by: replacement, to: .notKept, from: Self.at(10, 0), until: nil
        )
        let newest = try await Self.newest(Self.feed([first, second]), lastLook: Self.at(9, 30))
        #expect(Self.said(newest.lines).map(\.words) == ["A program named Cursor is online."])
    }

    /// The program was found to be a browser before the look, and an address of it came after: no line names one.
    @Test func `what came since the look has no place of a program known to be a browser`() async throws {
        let arc = try NetworkProgramsTests.subject("Arc")
        let found = try NetworkProgramsTests.connection(
            by: arc, to: .ofBrowser, from: Self.at(9, 0), until: Self.at(9, 1)
        )
        let late = try Self.seen(1, by: arc, from: Self.at(9, 40), until: Self.at(9, 41))
        let plain = try await Self.newest(Self.feed([late]), lastLook: Self.at(9, 30))
        #expect(Self.said(plain.lines).first?.words.contains("203.0.113.1") == true, "there is one to hide")
        let newest = try await Self.newest(Self.feed([found, late]), lastLook: Self.at(9, 30))
        #expect(newest.lines?.heading == .sinceYouLooked)
        #expect(Self.said(newest.lines) == [Said("09:40", "Arc was online.")])
    }

    /// A session's start, a read of a secret and a stretch that Sight could not see are told as in Activity: under the
    /// heading where they are newer than the look, and not where they are older.
    @Test func `what is no connection is told as new only after its own time`() async throws {
        let read = "Claude Code read your AWS credentials file."
        let feed = try Self.feed(seenBy: .everything)
        let before = try await Self.newest(feed, at: Self.at(9, 40), lastLook: Self.at(9, 39))
        #expect(before.lines?.heading == .sinceYouLooked && Self.said(before.lines).contains(Said("09:39", read)))
        let after = try await Self.newest(feed, at: Self.at(9, 45), lastLook: Self.at(9, 40))
        #expect(after.lines?.heading == .sinceYouLooked && !Self.said(after.lines).contains(Said("09:39", read)))
        let none = try await Self.newest(feed, at: Self.at(9, 40), lastLook: Self.at(9, 39, 56))
        #expect(none.lines?.heading == .earlierToday && Self.said(none.lines).contains(Said("09:39", read)))

        let gap = try AgentsDay.gap(in: .connections, from: Self.at(9, 10), to: Self.at(9, 20))
        let agent = try LookedDay.subject("Codex", isAgent: true)
        let gapped = try Self.feed([gap, Self.seen(1, by: agent, from: Self.at(9, 40), until: Self.at(9, 41))])
        let since = try await Self.newest(gapped, lastLook: Self.at(9, 15))
        #expect(since.lines?.entries.map(\.isLine) == [true, false], "it ended after the look")
        let later = try await Self.newest(gapped, lastLook: Self.at(9, 20))
        #expect(later.lines?.entries.map(\.isLine) == [true] && later.lines?.heading == .sinceYouLooked)
    }

    /// Nothing says when the person last looked, in the first showing of a run.
    @Test func `with no look the newest of today stand under earlier today`() async throws {
        for observer in DemoObserver.allCases {
            let feed = try Self.feed(seenBy: observer)
            let whole = try await ActivitySampledDayTests.read(feed)
            let newest = try await Self.newest(feed, lastLook: nil)
            #expect(newest.lines?.heading == .earlierToday)
            #expect(newest.lines?.entries.compactMap(\.line) == Array(whole.lines.prefix(5)))
        }
        #expect(try await Self.newest(Self.feed([]), lastLook: nil).lines == nil)
        let none = await ActivityFeed.unavailable().newestLines(
            through: AgentsDay.now, lastLook: nil, since: .changes { _ in [] }
        )
        #expect(none == nil)
    }
}
