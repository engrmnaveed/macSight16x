// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the first run's window reads of this Mac (docs/engineering/views.md §18.5): on the second screen Glance's four
/// tiles, on the last the meter, and on the other two, or out of sight, nothing.
@Suite(.hangCeiling)
@MainActor
struct FirstRunFeedTests {
    /// What a feed claimed, in order, and the picture that the menu bar has.
    @MainActor
    final class Given {
        var claims: [AttentionBoard.Claim] = []
        var meter: MeterPicture? = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)
    }

    /// A feed over the calm minute of Glance's tests, with its turns, its claims and the meter in the test's hands.
    @MainActor
    final class Stage {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        let clock = TestNow(GlanceFeedTests.openedAt)
        let turns = Turns()
        let given = Given()
        let feed: FirstRunFeed

        var claims: [AttentionBoard.Claim] {
            given.claims
        }

        init() {
            let (turns, given) = (turns, given)
            feed = FirstRunFeed(
                provider: provider,
                now: clock.closure,
                meter: { given.meter },
                claim: { given.claims.append($0) },
                waitForTurn: { await turns.wait() }
            )
        }

        /// Shows a screen that reads, and returns once it has read for the first time.
        func show(_ screen: FirstRunScreen) async {
            let taken = await turns.taken
            feed.show(screen)
            await turns.waitUntilTaken(taken + 1)
        }

        var shown: [String] {
            feed.vitals.map(GlanceTileText.shown) ?? []
        }
    }

    @Test func `the second screen has Glance's tiles as they are now, and again each second`() async {
        let stage = Stage()
        await GlanceFeedTests.calmMinute(stage.provider)
        await stage.show(.vitals)
        #expect(stage.shown == ["50%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        #expect(stage.feed.vitals?.now == GlanceFeedTests.openedAt)

        let next = Meter.at(61)
        await stage.provider.record(MeterSample.cpu(0.9, at: next))
        stage.clock.set(next.addingTimeInterval(0.01))
        await stage.turns.letOneCome()
        #expect(stage.shown.first == "90%")
    }

    /// The meter claims its own, so the last screen asks for nothing.
    @Test func `each screen claims what it shows, and the window out of sight nothing`() async {
        let stage = Stage()
        await stage.show(.vitals)
        stage.feed.show(.connections)
        await stage.show(.menuBar)
        stage.feed.show(nil)
        let three = AttentionBoard.Claim(sources: MeterSources.all)
        let four = AttentionBoard.Claim(sources: MeterSources.all.union([BatteryMetric.source]))
        #expect(stage.claims == [three, four, .none, .none, .none])
    }

    @Test func `the last screen has the menu bar's picture, and none before there is one`() async {
        let stage = Stage()
        stage.given.meter = nil
        await stage.show(.menuBar)
        #expect(stage.feed.vitals == nil)

        stage.given.meter = MeterPicture(cpu: 3, memory: 2, network: 1, agents: 0)
        await stage.turns.letOneCome()
        #expect(stage.feed.vitals?.meter == stage.given.meter)
        #expect(await stage.provider.pointReads.isEmpty)
    }

    /// A screen that comes back, and a window that does, begins with nothing until it has read: never with a while ago.
    @Test(arguments: [.welcome, .connections, .menuBar, nil] as [FirstRunScreen?])
    func `nothing of a screen is left when another comes`(next: FirstRunScreen?) async {
        let stage = Stage()
        await GlanceFeedTests.calmMinute(stage.provider)
        await stage.show(.vitals)
        #expect(stage.feed.vitals != nil)
        stage.feed.show(next)
        #expect(stage.feed.vitals == nil)
    }

    /// The same screen said again, as when the window comes to the front, begins nothing anew.
    @Test func `a screen that stays reads on as it did`() async {
        let stage = Stage()
        await GlanceFeedTests.calmMinute(stage.provider)
        await stage.show(.vitals)
        let claims = stage.claims.count
        stage.feed.show(.vitals)
        #expect(stage.feed.vitals != nil)
        #expect(await stage.turns.taken == 1)
        #expect(stage.claims.count == claims)
    }

    /// As the app joins it: the board tells the sampler while the screen is there, and no longer.
    @Test func `through the app's wiring the battery is watched while the second screen is there`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        let clock = TestNow(GlanceFeedTests.openedAt)
        let wiring = VitalsWiring(
            demo: DemoVitalsInput(provider: provider, now: clock.closure), storeSession: { _, _ in }
        )
        let board = AttentionBoard(provider: provider, processes: nil, now: clock.closure)
        let feed = wiring.makeFirstRunFeed(board: board, meter: { nil })
        feed.show(.vitals)
        while feed.vitals == nil {
            await Task.yield()
        }
        await board.settle()
        #expect(await provider.attentions.last == VitalsAttention(watched: GlanceAttentionTests.withBattery))
        feed.show(nil)
        await board.settle()
        #expect(await provider.attentions.last == .background)
    }
}
