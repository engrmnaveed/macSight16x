// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// When the person last looked, as the Now section's feed tells it (views.md §16.4, §16.5): each read that is shown,
/// ended as Now goes out of sight or its window closes, and kept over both.
@Suite(.hangCeiling)
@MainActor
struct NowFeedLookTests {
    typealias Stage = NowStage

    /// The first showing of a run has no look to go by. After it the lines go by it, in this window and in the next.
    @Test(arguments: [false, true])
    func `what came since the last look is told, in this window and in the next`(closes: Bool) async throws {
        let (look, clock) = (NowLastLook.controlled(), Stage.Clock(AgentsDay.at(9, 43)))
        let source = try Stage.sample()
        let first = Stage(clock: clock, look: look, source: { source })
        await first.show()
        #expect(try first.day().lines?.heading == .earlierToday)
        if closes {
            first.feed.close()
        } else {
            first.feed.setShown(false)
        }
        #expect(look.moment == AgentsDay.at(9, 43))
        clock.set(AgentsDay.now)
        let next = closes ? Stage(clock: clock, look: look, source: { source }) : first
        await next.show()
        let staying = try Stage(source: Stage.source(seenBy: .everything))
        await staying.show()
        #expect(try next.day().lines?.heading == .sinceYouLooked)
        #expect(try next.lines() == staying.lines(), "as after a look that is given")
        #expect(look.moment == AgentsDay.at(9, 43), "while a person looks, the look before counts")
        next.feed.close()
        #expect(look.moment == AgentsDay.now)
    }

    /// What was grouped for the lines since the look goes with the page, and while it stays it is made once.
    @Test(arguments: [false, true])
    func `out of sight nothing is kept for the lines since the look`(closes: Bool) async throws {
        let source = try Stage.sample()
        let stage = Stage(source: { source })
        await stage.show()
        func worded() async -> Int? {
            await source.activity.newestLines(
                through: AgentsDay.now, lastLook: AgentsDay.at(9, 43), since: source.sinceLook, clock: .held()
            )?.worded
        }
        #expect(await worded() == 0, "in sight it is kept")
        if closes {
            stage.feed.close()
        } else {
            stage.feed.setShown(false)
        }
        await stage.feed.lettingGo?.value
        #expect(try await #require(worded()) > 0)
    }

    /// Read at 10:02, with the connections only through 09:50: what came between the two was never on the page. By the
    /// moment of the read it would be older than the look, and nothing would ever tell the person of it.
    @Test func `the look is how far the connections had been read, and what came after that is told as new`()
        async throws
    {
        let look = NowLastLook.controlled()
        let behind = try GlanceDay.reading(
            GlanceDay.reading(), connectionsThrough: .known(AgentsDay.at(9, 50))
        )
        let stage = Stage(look: look, source: { Stage.given(behind) })
        await stage.show()
        stage.feed.setShown(false)
        #expect(look.moment == AgentsDay.at(9, 50))
        let next = try Stage(look: look, source: Stage.source(seenBy: .everything))
        await next.show()
        #expect(try next.day().lines?.heading == .sinceYouLooked)
        #expect(try next.lines().contains("09:58 Cursor received 4.1 MB from GitHub."))
    }

    /// A day worded again is of a read that was shown already.
    @Test func `a day worded again is no look of its own`() async throws {
        let look = NowLastLook.controlled()
        let source = try Stage.source(seenBy: .everything)
        let stage = Stage(look: look, refresh: .whenTold, callLimit: Gate(), source: source)
        await stage.show()
        stage.feed.dayHasNewData()
        await stage.settle()
        await stage.turn(at: 240)
        #expect(try stage.day().actors.heading == .working)
        stage.feed.setShown(false)
        #expect(look.moment == AgentsDay.now)
    }

    /// "Nothing new since 09:40." is of the whole day. After a look at 09:55 no line since then has a mark, and they
    /// alone would not say since when.
    @Test func `since when nothing was new goes by the whole day, and not by the lines since the look`() async throws {
        let stage = try Stage(
            look: NowLastLook.controlled(staysAt: AgentsDay.at(9, 55)), source: Stage.source(seenBy: .everything)
        )
        await stage.connect(.connected)
        await stage.show()
        let lines = try #require(stage.day().lines)
        #expect(lines.heading == .sinceYouLooked && lines.entries.allSatisfy { $0.line?.notice == nil })
        #expect(stage.feed.page.status == NowFeedReadTests.quiet)
    }

    /// The clock set back an hour between two looks: the later one counts, though it is of an earlier moment. A look
    /// that never went back would leave the page with nothing new for an hour.
    @Test func `a look goes back with the clock`() async throws {
        let (look, clock) = (NowLastLook.controlled(), Stage.Clock(AgentsDay.now))
        let stage = try Stage(clock: clock, look: look, source: Stage.source(seenBy: .everything))
        await stage.show()
        stage.feed.setShown(false)
        #expect(look.moment == AgentsDay.now)
        clock.set(AgentsDay.at(9, 2))
        await stage.show()
        #expect(try stage.day().lines?.heading == .earlierToday, "nothing false is said meanwhile")
        stage.feed.setShown(false)
        #expect(look.moment == AgentsDay.at(9, 2))
        clock.set(AgentsDay.at(9, 20))
        await stage.show()
        #expect(try stage.day().lines?.heading == .sinceYouLooked)
    }
}
