// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// A session whose own program is a browser has no place on Activity's page, by what the day's own source says of it in
/// each telling (views.md §16.5). The connections of such a session are as any agent's, so nothing else on the page
/// tells it: the Now page says it too, and it may be read later than Activity, or never.
@Suite(.hangCeiling)
@MainActor
struct ActivityBrowserSessionTests {
    typealias Sampled = ActivitySampledDayTests
    typealias Clock = ActivityFeedTests.Clock

    nonisolated static let nextMidnight = NetworkDay.midnight.addingTimeInterval(86400)

    nonisolated static func nextDay(_ minute: Int) -> Date {
        nextMidnight.addingTimeInterval(TimeInterval(minute * 60))
    }

    /// A book of the store and what was seen in it: one connection of the agent's to 203.0.113.1.
    struct Book: Sendable {
        let begins: Date
        let book: LedgerBook
        let seen: BurstGrouper.Input
    }

    /// A day, the day after it, and that day once the person erased the activity at half past midnight.
    static func books(of agent: Subject) throws -> [Book] {
        let erased = nextDay(30)
        return try [
            (NetworkDay.midnight, NetworkDay.book(), NetworkDay.at(10, 0)),
            (nextMidnight, NetworkDay.book(midnight: nextMidnight), nextDay(1)),
            (erased, NetworkDay.book(midnight: nextMidnight, erased: erased), nextDay(31)),
        ].map { begins, book, first in
            let seen = try NetworkProgramsTests.connection(
                by: agent, to: NetworkProgramsTests.address(1), from: first, until: first.addingTimeInterval(60)
            )
            return Book(begins: begins, book: book, seen: seen)
        }
    }

    /// A source that tells the book of the moment it is asked at, and with each telling which sessions it treats as a
    /// browser's.
    static func source(of agent: Subject, saying browsers: Set<SessionID>) throws -> DaySource {
        let books = try books(of: agent)
        return .telling(coverage: .looks) { position, moment in
            let now = books.last { $0.begins <= moment } ?? books[0]
            let from = position.flatMap { $0.book == now.book ? $0 : nil }
            let read = BurstGrouper.Input.watermark(DemoActivity.watermark(at: moment))
            return DayTelling(
                inputs: LedgerInputs(
                    of: now.book, after: from, mark: 1, inputs: from == nil ? [now.seen, read] : [read], .looks
                ),
                begun: [],
                sessions: DaySessions(browsers: browsers),
                coverage: .looks,
                closed: nil,
                unreadable: 0
            )
        }
    }

    /// Every word Activity has of a day at a depth, once it is opened there.
    static func opened(_ feed: ActivityFeed, at depth: Depth) async throws -> [String] {
        let timeline = try await Sampled.read(feed, depth: depth)
        feed.setShown(false)
        return timeline.lines.flatMap(words) + timeline.rows.map(ActivityBrowserTests.words)
    }

    static func words(_ line: ActivityLine) -> [String] {
        [line.spoken, line.addresses?.more].compactMap(\.self) + (line.addresses?.listed.map(\.text) ?? [])
    }

    static func namesPlace(_ words: [String]) -> Bool {
        words.contains { $0.contains("203.0.113.") }
    }

    /// Activity is read on one day. On the next the Now page is read at 00:05 and Activity opened at 00:06, and the
    /// same again after an erase at 00:30, or Activity alone is. The Now page has no word of the session either, so the
    /// source's own is all there is.
    @Test(arguments: Depth.allCases, [false, true])
    func `no book of a day names a place of a browser's session, whether or not Now was read`(
        depth: Depth, readsNow: Bool
    ) async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        for isBrowser in [false, true] {
            let clock = Clock(NetworkDay.at(10, 5))
            let feed = try Sampled.feed(Self.source(of: agent, saying: isBrowser ? [session] : []), clock)
            #expect(try await Self.namesPlace(Self.opened(feed, at: depth)) != isBrowser)
            for (minute, isErased) in [(5, false), (35, true)] {
                clock.set(Self.nextDay(minute))
                if isErased {
                    feed.dayBeganAgain()
                }
                if readsNow {
                    let now = try await NowActivityTests.newest(feed, at: clock.now, lastLook: nil)
                    let words = now.lines?.entries.compactMap(\.line).flatMap(Self.words) ?? []
                    #expect(!words.isEmpty && Self.namesPlace(words) != isBrowser)
                }
                clock.set(Self.nextDay(minute + 1))
                let words = try await Self.opened(feed, at: depth)
                #expect(!words.isEmpty && Self.namesPlace(words) != isBrowser, "\(minute): \(words)")
            }
        }
    }

    /// Without its place, the line says that the session was online and no more.
    @Test func `the line of a browser's session says that it was online`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        for (browsers, line) in [
            ([], "Claude Code was connected to 203.0.113.1."), ([session], "Claude Code was online."),
        ] {
            let feed = try Sampled.feed(Self.source(of: agent, saying: Set(browsers)), Clock(NetworkDay.at(10, 5)))
            #expect(try await Sampled.read(feed).lines.map(\.spoken) == [line])
        }
    }

    /// The lines since the look are told by a source of their own, and what it says of the sessions is enough by
    /// itself, as what Activity's says is.
    @Test(arguments: [false, true], [false, true])
    func `what came since the look names no place of a session that either source treats as a browser's`(
        saysActivity: Bool, saysLook: Bool
    ) async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        let (day, look) = try (
            Self.source(of: agent, saying: saysActivity ? [session] : []),
            Self.source(of: agent, saying: saysLook ? [session] : [])
        )
        let moment = NetworkDay.at(10, 5)
        let sample = try NowStage.sample()
        let stage = NowStage(clock: Clock(moment), look: NowLastLook.controlled(staysAt: NetworkDay.at(9, 0))) {
            NowFeed.Source(
                sample.agents,
                activity: Sampled.feed(day, Clock(moment)),
                sinceLook: look,
                context: sample.context
            )
        }
        await stage.show()
        let newest = try stage.day()
        #expect(newest.lines?.heading == .sinceYouLooked)
        let line = saysActivity || saysLook ? "Claude Code was online." : "Claude Code was connected to 203.0.113.1."
        #expect(newest.lines?.entries.compactMap(\.line?.spoken) == [line])
        stage.feed.stopDay()
    }
}
