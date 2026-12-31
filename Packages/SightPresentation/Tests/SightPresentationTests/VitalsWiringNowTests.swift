// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// The Now section's feed as the app makes it (`VitalsWiring.makeNowFeed`): demo mode's page at 10:02, live mode's
/// with no source, what it claims on the board, and that the hour's going reaches it.
@Suite(.hangCeiling)
@MainActor
struct VitalsWiringNowTests {
    typealias Base = VitalsWiringTests

    /// Returns once the feed has read the vitals so many times, and what it reads of the day.
    static func settle(_ feed: NowFeed, built count: Int = 1) async {
        await AgentsDay.waits { feed.vitalsBuilt >= count }
        await feed.reads.reading?.value
    }

    /// Demo mode's own clock, tables, agents and lines: B1's status, rows and strip, and the sources of its tiles
    /// claimed while it can be seen. It makes no source of this Mac's and lists no processes.
    ///
    /// It is the app's feed but for the limit of a read, which never passes: the app's is ten seconds, and a machine
    /// that builds much else at once can take longer over the day.
    @Test func `in demo mode Now at 10-02 is B1's`() async throws {
        let (factory, processFactory) = (CallCount(), CallCount())
        let wiring = Base.demoWiring(
            Base.session(), factory: factory, store: CallCount(), processFactory: processFactory
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let source = try NowStage.sample()
        let look = NowLastLook.controlled(staysAt: AgentsDay.at(9, 43))
        let feed = wiring.makeNowFeed(
            board: board, lastLook: look, isOfLooks: false, refresh: .everyMinute,
            waitForLimit: { await AgentsDay.untilCancelled() }, source: { source }
        )
        #expect(board.wanted == .background)
        feed.setShown(true)
        await Self.settle(feed)
        #expect(GlanceTileText.shown(feed.vitals.tiles, in: feed.vitals.window)
            == ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        #expect(feed.page.status == NowFeedReadTests.quiet)
        guard case let .listed(day) = feed.page.content else { throw AgentsFixtureFailure.otherPage }
        #expect(day.actors.rows.map { AgentsDay.drawn($0.name) } == ["Claude Code", "Claude Code", "OpenClaw"])
        #expect(day.lines?.heading == .sinceYouLooked && day.lines?.entries.count == NowLines.maximumLines)
        let tiles = AttentionBoard.Attention(vitals: VitalsAttention(watched: NowFeedReadTests.laptop))
        #expect(board.wanted == tiles && !board.wantsConnections)
        feed.close()
        #expect(board.wanted == .background && factory.value == 0 && processFactory.value == 0)
        #expect(!wiring.isReadingProcesses)
    }

    /// The System section makes and takes back its claim by itself, as one section goes out of sight and another comes.
    @Test func `the claim is apart from the System section's`() async {
        let wiring = Base.demoWiring(Base.session(), factory: CallCount(), store: CallCount())
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let feed = wiring.makeNowFeed(
            board: board, lastLook: NowLastLook(), isOfLooks: false, refresh: .whenTold, source: nil
        )
        feed.setShown(true)
        await Self.settle(feed)
        board.withdraw(.window)
        #expect(board.wanted.vitals.watched == NowFeedReadTests.laptop)
        board.claim(AttentionBoardTests.overview, for: .window)
        feed.setShown(false)
        #expect(board.wanted.vitals.watched == AttentionBoardTests.overview.sources)
    }

    /// The person can have the hour erased while the window shows Now.
    @Test func `the hour's going reaches a feed made here`() async {
        let wiring = Base.demoWiring(Base.session(), factory: CallCount(), store: CallCount())
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let feed = wiring.makeNowFeed(
            board: board, lastLook: NowLastLook(), isOfLooks: false, refresh: .whenTold, source: nil
        )
        feed.setShown(true)
        await Self.settle(feed)
        let shown = feed.vitals
        feed.setShown(false)
        #expect(feed.vitals == shown)
        wiring.hourHolders.tellErased()
        #expect(feed.vitals == .notRead(at: wiring.now()))
    }
}
