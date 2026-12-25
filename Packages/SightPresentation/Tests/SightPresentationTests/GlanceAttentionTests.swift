// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the sampler is told while Glance is open, and demo mode with Glance (docs/engineering/views.md §6.4, §6.7):
/// on the strip the fourth tile's source is watched only while Glance is open; a dropdown's source and the process
/// list only while it shows, with the fourth tile's source kept, released on going back and on closing; nothing is
/// watched while the displays sleep; and demo mode makes no source and opens no store, whether Glance is opened or
/// not. Glance claims on the attention board as the app wires it (views.md §11). The meter claims its own three here,
/// so they stay watched throughout; `MeterChoiceTests` has it claim none.
@Suite(.hangCeiling)
@MainActor
struct GlanceAttentionTests {
    static let meter: Set<MetricSourceID> = MeterSources.all
    static let withBattery: Set<MetricSourceID> = MeterSources.all.union([BatteryMetric.source])

    /// A meter feed and Glance over one scripted provider, one per-process provider and one attention board, as the
    /// app wires them.
    struct Wired {
        let meter: MeterFeed<CountingDisplay>
        let glance: GlanceFeed
        let provider: ScriptedProvider
        let processes: ScriptedProcesses
        let board: AttentionBoard
        let clock: TestNow
    }

    /// Glance's feed as the app makes it: it claims on the board for Glance, and reads processes from `processes`.
    static func glance(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        presenter: MeterPresenter<CountingDisplay>,
        board: AttentionBoard,
        processes: (any ProcessUsageProvider)? = nil,
        refreshInterval: Duration = .seconds(1)
    ) -> GlanceFeed {
        GlanceFeed(
            provider: provider,
            now: now,
            meter: { presenter.picture },
            board: board,
            agents: .unavailable(),
            processes: processes,
            holdProcesses: { _ in },
            refreshInterval: refreshInterval
        )
    }

    static func wired(table: [MetricSourceID: SourceCapabilities] = DropdownFeedTests.table) async -> Wired {
        let provider = ScriptedProvider(table: table)
        let processes = ScriptedProcesses()
        let clock = TestNow(GlanceFeedTests.openedAt)
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: provider, processes: processes, now: clock.closure)
        let meter = MeterFeed(provider: provider, now: clock.closure, presenter: presenter, board: board)
        let glance = glance(
            provider: provider,
            now: clock.closure,
            presenter: presenter,
            board: board,
            processes: processes,
            refreshInterval: .seconds(3600)
        )
        _ = await meter.begin()
        return Wired(
            meter: meter,
            glance: glance,
            provider: provider,
            processes: processes,
            board: board,
            clock: clock
        )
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
        var table = DropdownFeedTests.table
        table[BatteryMetric.source] = .unavailable(.hardwareAbsent)
        let wired = await Self.wired(table: table)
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

    // MARK: - Dropdowns

    /// A dropdown claims its source and the process list while it shows, and keeps the strip's fourth tile's source,
    /// so the strip it goes back to finds that source read at its watched rule; going back releases the process list.
    @Test func `a dropdown claims its source and the processes while it shows, and going back releases them`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.board.settle()
        await wired.glance.show(.cpu)
        await wired.board.settle()
        #expect(wired.board.applied == AttentionBoard.Attention(
            vitals: VitalsAttention(watched: Self.withBattery),
            processes: true
        ))
        #expect(await wired.processes.watched == [true])
        await wired.glance.show(.memory)
        await wired.board.settle()
        #expect(await wired.processes.watched == [true])
        await wired.glance.back()
        await wired.board.settle()
        // The battery stays watched throughout, and the meter's three with it.
        #expect(await wired.provider.attentions == [
            VitalsAttention(watched: Self.meter),
            VitalsAttention(watched: Self.withBattery),
        ])
        #expect(await wired.processes.watched == [true, false])
    }

    /// The review's order: the battery read a second after Glance opens, a dropdown shown a second later and left
    /// eighteen seconds after that. The sampler is played by hand as the board told it: the battery every 5 seconds
    /// while watched, otherwise next a minute after its last read. Going back, the fourth tile reads the battery, never
    /// "No reading" for the second or two before its next read.
    @Test func `going back after a dropdown, the fourth tile still has its reading`() async throws {
        let wired = await Self.wired()
        let opened = GlanceFeedTests.openedAt
        let battery = { (seconds: Double) in
            MetricSample(
                source: BatteryMetric.source,
                time: opened.addingTimeInterval(seconds),
                readings: [MetricID(BatteryMetric.charge): .known(0.78)]
            )
        }
        await wired.glance.open()
        await wired.board.settle()
        await wired.provider.record(battery(1))
        wired.clock.set(opened.addingTimeInterval(2))
        await wired.glance.show(.cpu)
        await wired.board.settle()
        let watched = await wired.provider.attentions.last?.watched.contains(BatteryMetric.source) == true
        // As the sampler would read it: at its watched rule, or next at +61 s, after the dropdown is left.
        for second in [6.0, 11, 16] where watched {
            await wired.provider.record(battery(second))
        }
        wired.clock.set(opened.addingTimeInterval(20))
        await wired.glance.back()
        let model = try #require(wired.glance.model)
        #expect(GlanceTileText.shown(model).last == "78%")
    }

    @Test func `closing on a dropdown releases its claim`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.glance.show(.memory)
        await wired.board.settle()
        #expect(await wired.processes.watched == [true])
        wired.glance.close()
        await wired.board.settle()
        #expect(await wired.provider.attentions.last == VitalsAttention(watched: Self.meter))
        #expect(await wired.processes.watched == [true, false])
        #expect(wired.board.applied == AttentionBoard.Attention(vitals: VitalsAttention(watched: Self.meter)))
    }

    @Test func `nothing is watched while the displays sleep, a dropdown shown or not`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.glance.show(.cpu)
        await wired.board.settle()
        wired.board.setVisibility(MeterVisibility(screensAreAwake: false))
        await wired.board.settle()
        #expect(wired.board.applied == .background)
        #expect(await wired.processes.watched == [true, false])
        wired.board.setVisibility(MeterVisibility())
        await wired.board.settle()
        #expect(await wired.processes.watched == [true, false, true])
        wired.glance.close()
        await wired.board.settle()
        #expect(await wired.processes.watched == [true, false, true, false])
    }

    // MARK: - Demo mode

    /// Glance at 10:02 in demo mode reads the copy guide's sample vitals (§8) through the app's own wiring.
    @Test func `in demo mode Glance at 10:02 reads the copy guide's vitals`() async throws {
        let wiring = VitalsWiringTests.demoWiring(VitalsWiringTests.session(), factory: CallCount(), store: CallCount())
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: true, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        _ = await meter.begin()
        let glance = wiring.makeGlanceFeed(board: board, meter: { presenter.picture }, agents: .unavailable())
        await glance.open()
        let model = try #require(glance.model)
        #expect(model.now == VitalsWiringTests.now)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        #expect(GlanceTileText.shown(model) == ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        #expect(model.status == GlanceStatus(sentence: GlanceStatusText.sentence, detail: nil))
        #expect(model.meter == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
        glance.close()
    }

    @Test func `demo mode makes no source and opens no store with Glance opened, its dropdowns shown and closed`()
        async
    {
        let factory = CallCount()
        let store = CallCount()
        let processFactory = CallCount()
        let session = VitalsWiringTests.session()
        let wiring = VitalsWiringTests.demoWiring(
            session,
            factory: factory,
            store: store,
            processFactory: processFactory,
            processes: session.processUsage
        )
        wiring.start()
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: true, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        meter.start()
        let glance = wiring.makeGlanceFeed(
            board: board,
            meter: { presenter.picture },
            refreshInterval: .milliseconds(10)
        )
        for _ in 0 ..< 3 {
            await glance.open()
            try? await Task.sleep(for: .milliseconds(30))
            await glance.show(.cpu)
            try? await Task.sleep(for: .milliseconds(30))
            for kind in DropdownKind.allCases {
                await glance.show(kind)
            }
            await glance.back()
            glance.close()
        }
        meter.stop()
        await wiring.stop(within: .seconds(5))
        #expect(factory.value == 0)
        #expect(store.value == 0)
        #expect(processFactory.value == 0)
        #expect(!wiring.isReadingProcesses)
        #expect(wiring.provider is DemoVitalsProvider)
    }
}
