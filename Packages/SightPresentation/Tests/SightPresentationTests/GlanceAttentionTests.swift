// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the sampler is told while Glance is open, and demo mode with Glance (docs/engineering/views.md §6.4): the
/// fourth tile's source is watched only while Glance is open, nothing is watched while the displays sleep, and demo
/// mode makes no source and opens no store, whether Glance is opened or not. Glance claims its source on the attention
/// board as the app wires it (views.md §11).
@MainActor
struct GlanceAttentionTests {
    static let meter: Set<MetricSourceID> = MeterSources.all
    static let withBattery: Set<MetricSourceID> = MeterSources.all.union([BatteryMetric.source])

    /// A meter feed and Glance over one scripted provider and one attention board, as the app wires them.
    struct Wired {
        let meter: MeterFeed<CountingDisplay>
        let glance: GlanceFeed
        let provider: ScriptedProvider
        let board: AttentionBoard
    }

    /// Glance's feed as the app makes it: its sources claimed on the board for Glance.
    static func glance(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        presenter: MeterPresenter<CountingDisplay>,
        board: AttentionBoard,
        refreshInterval: Duration = .seconds(1)
    ) -> GlanceFeed {
        GlanceFeed(
            provider: provider,
            now: now,
            meter: { presenter.picture },
            watch: { board.claim(AttentionBoard.Claim(sources: $0), for: .glance) },
            refreshInterval: refreshInterval
        )
    }

    static func wired(table: [MetricSourceID: SourceCapabilities] = GlanceTable.laptop) async -> Wired {
        let provider = ScriptedProvider(table: table)
        let clock = TestNow(GlanceFeedTests.openedAt)
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: provider, processes: nil, now: clock.closure)
        let meter = MeterFeed(provider: provider, now: clock.closure, presenter: presenter, board: board)
        let glance = glance(
            provider: provider,
            now: clock.closure,
            presenter: presenter,
            board: board,
            refreshInterval: .seconds(3600)
        )
        _ = await meter.begin()
        return Wired(meter: meter, glance: glance, provider: provider, board: board)
    }

    @Test func `the battery is watched while Glance is open, and not before or after`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.board.settle()
        wired.glance.close()
        await wired.board.settle()
        #expect(await wired.provider.attentions == [
            VitalsAttention(watched: Self.meter),
            VitalsAttention(watched: Self.withBattery),
            VitalsAttention(watched: Self.meter),
        ])
    }

    @Test func `on a Mac without a battery the disk is watched while Glance is open`() async {
        let wired = await Self.wired(table: GlanceTable.desktop)
        await wired.glance.open()
        await wired.board.settle()
        #expect(await wired.provider.attentions.last == VitalsAttention(
            watched: Self.meter.union([DiskSpaceMetrics.source])
        ))
    }

    @Test func `nothing is watched while the displays sleep, Glance open or not`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.board.settle()
        wired.board.setVisibility(MeterVisibility(screensAreAwake: false))
        await wired.board.settle()
        wired.board.setVisibility(MeterVisibility())
        await wired.board.settle()
        #expect(await wired.provider.attentions == [
            VitalsAttention(watched: Self.meter),
            VitalsAttention(watched: Self.withBattery),
            .background,
            VitalsAttention(watched: Self.withBattery),
        ])
    }

    /// Adding Glance's source leaves the meter's sources watched since they were: their readings are not judged
    /// again at the slower interval.
    @Test func `opening Glance does not restart the meter's watch`() async {
        let wired = await Self.wired()
        let before = wired.meter.watchedSince
        #expect(before != nil)
        await wired.glance.open()
        await wired.board.settle()
        #expect(wired.meter.watchedSince == before)
    }

    // MARK: - Demo mode

    /// Glance at 10:02 in demo mode reads the copy guide's sample vitals (§8) through the app's own wiring.
    @Test func `in demo mode Glance at 10:02 reads the copy guide's vitals`() async throws {
        let wiring = VitalsWiringTests.demoWiring(VitalsWiringTests.session(), factory: CallCount(), store: CallCount())
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: true, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        _ = await meter.begin()
        let glance = Self.glance(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        await glance.open()
        let model = try #require(glance.model)
        #expect(model.now == VitalsWiringTests.now)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        #expect(GlanceTileText.shown(model) == ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        #expect(model.status == GlanceStatus(sentence: GlanceStatusText.sentence, detail: nil))
        #expect(model.meter == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
        glance.close()
    }

    @Test func `demo mode makes no source and opens no store with Glance opened and closed`() async {
        let factory = CallCount()
        let store = CallCount()
        let wiring = VitalsWiringTests.demoWiring(VitalsWiringTests.session(), factory: factory, store: store)
        wiring.start()
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: true, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        meter.start()
        let glance = Self.glance(
            provider: wiring.provider,
            now: wiring.now,
            presenter: presenter,
            board: board,
            refreshInterval: .milliseconds(10)
        )
        for _ in 0 ..< 3 {
            await glance.open()
            try? await Task.sleep(for: .milliseconds(30))
            glance.close()
        }
        meter.stop()
        await wiring.stop(within: .seconds(5))
        #expect(factory.value == 0)
        #expect(store.value == 0)
        #expect(wiring.provider is DemoVitalsProvider)
    }
}
