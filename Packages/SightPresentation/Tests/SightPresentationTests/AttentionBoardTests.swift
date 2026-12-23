// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The one place the app tells the samplers what is watched (docs/engineering/views.md §11): the union of what the
/// meter, Glance and the main window's System section claim, nothing while the displays sleep or the session is
/// switched out, and processes watched while any claim asks for them.
@Suite(.hangCeiling)
@MainActor
struct AttentionBoardTests {
    typealias Claim = AttentionBoard.Claim

    static let start = Date(timeIntervalSince1970: 1_796_205_600)
    static let meter = Claim(sources: MeterSources.all)
    static let glance = Claim(sources: [BatteryMetric.source])
    static let overview = SystemPresence.claim(for: .overview, at: .glance)
    static let cpuDetail = SystemPresence.claim(for: .cpu, at: .glance)

    static func watched(_ sources: Set<MetricSourceID>) -> VitalsAttention {
        VitalsAttention(watched: sources)
    }

    /// A board over a scripted provider and a scripted per-process provider, on a clock the test moves.
    struct Board {
        let board: AttentionBoard
        let provider: ScriptedProvider
        let processes: ScriptedProcesses
        let clock: TestNow
    }

    static func board(meterClaims: Bool = true) async -> Board {
        let provider = ScriptedProvider()
        let processes = ScriptedProcesses()
        let clock = TestNow(start)
        let board = AttentionBoard(provider: provider, processes: processes, now: clock.closure)
        if meterClaims {
            board.claim(meter, for: .meter)
            await board.settle()
        }
        return Board(board: board, provider: provider, processes: processes, clock: clock)
    }

    // MARK: - The union

    /// The board tells the samplers in a task of its own, with nobody settling it: in the app nothing does, so
    /// Glance's tile, the window's claims and the displays sleeping reach the samplers this way alone.
    @Test func `the board tells the samplers on its own`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        await fixture.provider.waitForAttentions(2)
        #expect(await fixture.provider.attentions.last == Self.watched(Self.overview.sources))
        fixture.board.setVisibility(MeterVisibility(screensAreAwake: false))
        await fixture.provider.waitForAttentions(3)
        #expect(await fixture.provider.attentions.last == .background)
    }

    @Test func `the meter's claim is told once the board settles`() async {
        let fixture = await Self.board()
        #expect(await fixture.provider.attentions == [Self.watched(MeterSources.all)])
        #expect(await fixture.processes.watched.isEmpty)
        #expect(fixture.board.applied == AttentionBoard.Attention(vitals: Self.watched(MeterSources.all)))
    }

    @Test func `while Glance claims its source it is watched, and not after`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.glance, for: .glance)
        await fixture.board.settle()
        fixture.board.withdraw(.glance)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions == [
            Self.watched(MeterSources.all),
            Self.watched(MeterSources.all.union([BatteryMetric.source])),
            Self.watched(MeterSources.all),
        ])
    }

    @Test func `the System overview adds its sources and processes, and closing it takes them away`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        await fixture.board.settle()
        fixture.board.withdraw(.window)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions == [
            Self.watched(MeterSources.all),
            Self.watched([
                CPUFacts.source, MemoryFacts.source, NetworkMetrics.source, DiskIOMetrics.source,
                DiskSpaceMetrics.source, BatteryMetric.source, TemperatureMetric.source, FanMetric.source,
                GPUMetric.source,
            ]),
            Self.watched(MeterSources.all),
        ])
        #expect(await fixture.processes.watched == [true, false])
    }

    @Test func `the CPU detail watches the processor and processes`() async {
        let fixture = await Self.board(meterClaims: false)
        fixture.board.claim(Self.cpuDetail, for: .window)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions == [Self.watched([CPUFacts.source])])
        #expect(await fixture.processes.watched == [true])
    }

    @Test func `going from the overview to the CPU detail keeps processes watched`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        await fixture.board.settle()
        fixture.board.claim(Self.cpuDetail, for: .window)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions.last == Self.watched(MeterSources.all))
        #expect(await fixture.processes.watched == [true])
    }

    @Test func `a source two consumers claim stays watched when one of them withdraws`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.glance, for: .glance)
        fixture.board.claim(Self.overview, for: .window)
        await fixture.board.settle()
        fixture.board.withdraw(.window)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions.last == Self.watched(MeterSources.all.union([BatteryMetric.source])))
        #expect(await fixture.processes.watched == [true, false])
    }

    // MARK: - What can be seen

    @Test func `nothing is watched while the displays sleep, whatever is claimed, and the union comes back`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        await fixture.board.settle()
        fixture.board.setVisibility(MeterVisibility(screensAreAwake: false))
        await fixture.board.settle()
        fixture.board.setVisibility(MeterVisibility())
        await fixture.board.settle()
        let overview = Self.watched(Self.overview.sources)
        #expect(await fixture.provider.attentions == [
            Self.watched(MeterSources.all), overview, .background, overview,
        ])
        #expect(await fixture.processes.watched == [true, false, true])
    }

    @Test func `nothing is watched while the session is switched out`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.glance, for: .glance)
        fixture.board.setVisibility(MeterVisibility(sessionIsActive: false))
        await fixture.board.settle()
        #expect(await fixture.provider.attentions.last == .background)
        #expect(fixture.board.wanted == .background)
    }

    // MARK: - Telling once

    @Test func `the same claim or visibility again tells nothing`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.meter, for: .meter)
        fixture.board.setVisibility(MeterVisibility())
        await fixture.board.settle()
        fixture.board.withdraw(.glance)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions.count == 1)
        #expect(await fixture.processes.watched.isEmpty)
    }

    /// Changes made before the board runs are told as one: the latest. An open and a close of the window in the same
    /// turn of the main actor tell the samplers nothing.
    @Test func `changes made before the board settles are told once, the latest`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        fixture.board.withdraw(.window)
        fixture.board.claim(Self.glance, for: .glance)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions == [
            Self.watched(MeterSources.all),
            Self.watched(MeterSources.all.union([BatteryMetric.source])),
        ])
        #expect(await fixture.processes.watched.isEmpty)
    }

    /// A caller that waits while the board is already telling the providers returns only once what it asked is told.
    @Test func `settling waits for a change already being told`() async {
        let fixture = await Self.board()
        fixture.board.claim(Self.overview, for: .window)
        // Let the board's own task start telling the providers, then ask for more while it does.
        await Task.yield()
        fixture.board.claim(Self.glance, for: .glance)
        await fixture.board.settle()
        #expect(fixture.board.applied == fixture.board.wanted)
        #expect(await fixture.provider.attentions.last == Self.watched(Self.overview.sources))
    }

    @Test func `with no per-process provider, processes are claimed but nobody is told`() async {
        let provider = ScriptedProvider()
        let board = AttentionBoard(provider: provider, processes: nil, now: TestNow(Self.start).closure)
        board.claim(Self.overview, for: .window)
        await board.settle()
        #expect(board.applied?.processes == true)
        #expect(await provider.attentions == [Self.watched(Self.overview.sources)])
    }

    // MARK: - Since when

    /// A reading taken before a source was watched is judged at its slower interval (views.md §6.3), so the time a
    /// source became watched must not move when another consumer claims it too.
    @Test func `a source's watch begins when it is first watched, and another claim does not restart it`() async {
        let fixture = await Self.board()
        let first = fixture.board.watch(of: MeterSources.all)
        #expect(first == MeterWatch(isWatched: true, since: Self.start))
        fixture.clock.set(Self.start.addingTimeInterval(30))
        fixture.board.claim(Self.overview, for: .window)
        await fixture.board.settle()
        #expect(fixture.board.watch(of: MeterSources.all) == first)
        #expect(fixture.board.watch(of: [DiskIOMetrics.source]).since == Self.start.addingTimeInterval(30))
        #expect(fixture.board.watch(of: Self.overview.sources).since == Self.start.addingTimeInterval(30))
    }

    @Test func `a source released and watched again is watched since the second time`() async {
        let fixture = await Self.board()
        fixture.board.setVisibility(MeterVisibility(screensAreAwake: false))
        await fixture.board.settle()
        #expect(fixture.board.watch(of: MeterSources.all) == .background)
        fixture.clock.set(Self.start.addingTimeInterval(600))
        fixture.board.setVisibility(MeterVisibility())
        await fixture.board.settle()
        #expect(fixture.board.watch(of: MeterSources.all) == MeterWatch(
            isWatched: true,
            since: Self.start.addingTimeInterval(600)
        ))
        #expect(fixture.board.watchedSince(CPUFacts.source) == Self.start.addingTimeInterval(600))
        #expect(fixture.board.watchedSince(BatteryMetric.source) == nil)
    }

    @Test func `an empty set of sources is not watched`() async {
        let fixture = await Self.board()
        #expect(fixture.board.watch(of: []) == .background)
    }
}
