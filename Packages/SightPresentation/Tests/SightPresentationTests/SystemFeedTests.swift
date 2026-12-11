// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Waits, without reading a clock, until a condition holds or many turns have passed. Returns whether it held.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0 ..< 2000 {
        if await condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}

/// System's feed over a scripted sampler, a store fixture and a scripted per-process provider (docs/engineering/
/// views.md §10): what it claims and when, what the view is handed for each state, and when it reads what.
@MainActor
struct SystemFeedTests {
    typealias World = SystemWorld
    static let base = History.base

    /// A world with the sampler's whole hour recorded up to now, shown.
    static func shown(
        history: VitalsHistoryHandle.State = .closed,
        range: SystemRange = .hour,
        values: SystemValues = SystemValues(),
        stopped: [MetricSourceID: TimeInterval] = [:],
        from: TimeInterval = -3599
    ) async -> World {
        var world = await World.make(history: history, values: values, range: range)
        world.stopped = stopped
        await world.record(from: from)
        await world.show()
        return world
    }

    // MARK: - Claims

    @Test func `the System section claims its sources and processes while shown, and releases them after`() async {
        let world = await World.make()
        await world.record(from: -10)
        await world.show()
        let overview = VitalsAttention(watched: SystemPresence.overviewSources)
        #expect(await world.provider.attentions == [overview])
        world.feed.setPage(.cpu)
        await world.board.settle()
        #expect(await world.provider.attentions.last == VitalsAttention(watched: [CPUFacts.source]))
        world.feed.setPage(nil)
        await world.board.settle()
        #expect(await world.provider.attentions.last == .background)
        await world.show()
        world.feed.close()
        await world.board.settle()
        #expect(await world.provider.attentions == [
            overview, VitalsAttention(watched: [CPUFacts.source]), .background, overview, .background,
        ])
        #expect(await world.processes?.watched == [true, false, true, false])
        #expect(world.overview == nil)
    }

    /// Hidden, it stops listening: nothing is built at a wakeup, and its subscriptions end.
    @Test func `hidden, System builds nothing and stops listening`() async {
        let world = await Self.shown()
        let built = world.feed.overviewsBuilt
        world.feed.setPage(nil)
        await world.wakeup(at: 1)
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built)
        #expect(world.overview != nil)
        #expect(await eventually { await world.processes?.subscribers == 0 })
    }

    /// The review's sequence: System shown, then the displays asleep for five minutes while the sampler still wakes
    /// every five seconds. No page can be seen, so nothing is built; when they wake, the page is built again at once.
    @Test func `while the displays sleep System builds nothing, and builds again when they wake`() async {
        let world = await Self.shown()
        var presence = SystemPresence(windowIsOpen: true)
        presence.visibility = MeterVisibility(screensAreAwake: false)
        world.board.setVisibility(presence.visibility)
        world.feed.setPage(presence.page)
        let built = world.feed.overviewsBuilt
        for second in stride(from: 5, through: 300, by: 5) {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.overviewsBuilt == built)
        presence.visibility = MeterVisibility()
        world.board.setVisibility(presence.visibility)
        await world.show(presence.page ?? .cpu)
        #expect(world.feed.overviewsBuilt == built + 1)
        #expect(world.overview?.now == World.start.addingTimeInterval(300))
    }

    // MARK: - What the view is handed

    /// The copy guide's sample values, read through the provider: five panels, each value from the sampler's own
    /// readings, the lists not read yet before the first pass.
    @Test func `the first overview is built as System is shown, from the sampler's readings`() async throws {
        let world = await Self.shown()
        let overview = try #require(world.overview)
        let now = World.start
        #expect(overview.now == now)
        #expect(overview.range == .lastHour)
        #expect(overview.panels == [.cpu, .memory, .network, .disk, .battery])
        #expect(overview.cpu?.usage.now.state(at: now) == .value(0.23))
        #expect(overview.cpu?.load.state(at: now) == .value(2.41))
        #expect(overview.memory?.usage.now.state(at: now) == .value(0.61))
        #expect(overview.memory?.installed == .known(SystemTable.installed))
        #expect(overview.memory?.pressure == .normal)
        #expect(overview.network?.received.now.state(at: now) == .value(4_200_000))
        #expect(overview.network?.sent.now.state(at: now) == .value(310_000))
        #expect(overview.disk?.free.state(at: now) == .value(412_000_000_000))
        #expect(overview.disk?.total == .known(994_000_000_000))
        #expect(overview.disk?.read.now.state(at: now) == .value(18_000_000))
        #expect(overview.battery?.charge.now.state(at: now) == .value(0.78))
        #expect(overview.battery?.timeLine == .timeLeft(.known(18720)))
        #expect(overview.cpu?.users == .unknown(.notReported))
        #expect(overview.topUsers == .unknown(.notReported))
        #expect(overview.notices.isEmpty)
        #expect(!overview.isCollecting)
        #expect(overview.cpu?.usage.note == ChartNote.none)
        #expect(overview.cpu?.usage.history.points.count == 3600)
    }

    @Test func `with no per-process provider the lists are left out`() async throws {
        let world = await World.make(processes: false)
        await world.record(from: -60)
        await world.show()
        let overview = try #require(world.overview)
        #expect(overview.topUsers == nil)
        #expect(overview.cpu?.users == nil)
        #expect(overview.battery?.users == nil)
    }

    @Test func `each pass of the per-process sampler gives the lists`() async throws {
        let world = await Self.shown()
        await world.processes?.publish(SystemSnapshots.calm)
        #expect(await eventually { world.overview?.topUsers != .unknown(.notReported) })
        let overview = try #require(world.overview)
        guard case let .known(table) = overview.topUsers, case let .known(cpu) = overview.cpu?.users else {
            Issue.record("The lists are known after a pass")
            return
        }
        #expect(table.rows.count == 5)
        #expect(cpu.rows.first?.figure == .known(1.5 / 12))
    }

    /// Each panel is absent when the provider does not have its source; disk activity alone missing leaves the disk
    /// panel, whose lines cannot read.
    @Test(arguments: SystemPresence.overviewSources.sorted { $0.text < $1.text })
    func `a panel whose source the provider does not have is absent`(missing: MetricSourceID) async throws {
        var table = SystemTable.laptop
        table[missing] = nil
        let world = await World.make(table: table)
        await world.record(from: -60)
        await world.show()
        let overview = try #require(world.overview)
        let present: [MetricSourceID: Bool] = [
            CPUFacts.source: overview.cpu != nil,
            MemoryFacts.source: overview.memory != nil,
            NetworkMetrics.source: overview.network != nil,
            DiskSpaceMetrics.source: overview.disk != nil,
            BatteryMetric.source: overview.battery != nil,
        ]
        for (source, isPresent) in present {
            #expect(isPresent == (source != missing), "\(source)")
        }
        if missing == DiskIOMetrics.source {
            #expect(overview.disk?.read.now.availability == .unavailable(nil))
            #expect(overview.disk?.write.now.availability == .unavailable(nil))
        }
    }

    /// A source not in the provider's list has no panel; one in it that has not answered is drawn loading; a battery
    /// the Mac does not have is left out by the view; one that cannot read for another cause stays.
    @Test func `a panel is absent, loading, or unavailable as its source says`() async {
        var table = SystemTable.laptop
        table[BatteryMetric.source] = nil
        let notAnswered = await World.make(table: table, sources: Set(SystemTable.laptop.keys))
        await notAnswered.record(from: -60)
        await notAnswered.show()
        #expect(notAnswered.overview?.battery?.charge.now.availability == .notAnsweredYet)
        #expect(notAnswered.overview?.panels.contains(.battery) == true)

        let absent = await World.make(table: table, sources: Set(table.keys))
        await absent.show()
        #expect(absent.overview?.battery == nil)

        table[BatteryMetric.source] = .unavailable(.hardwareAbsent)
        let desktop = await World.make(table: table)
        await desktop.show()
        #expect(desktop.overview?.battery?.charge.now.availability == .unavailable(.notOnThisMac))
        #expect(desktop.overview?.panels == [.cpu, .memory, .network, .disk])

        table[BatteryMetric.source] = .unavailable(.interfaceMissing)
        let missing = await World.make(table: table)
        await missing.show()
        #expect(missing.overview?.panels.contains(.battery) == true)
    }

    /// F7, empty: a first run, five minutes of readings and a store that holds nothing yet.
    @Test(arguments: [SystemRange.hour, .day])
    func `a first run is collecting, and each chart says since when it has recorded`(range: SystemRange) async throws {
        let store = FixtureHistory(recordedThrough: nil)
        let world = await Self.shown(history: .open(store), range: range, from: -299)
        let overview = try #require(world.overview)
        #expect(overview.isCollecting)
        #expect(overview.cpu?.usage.note.recordedSince == Self.base.addingTimeInterval(-299))
        #expect(overview.cpu?.usage.note.missingHistory == nil)
        #expect(await store.reads.count == 1)
    }

    /// A stretch in which the sampler read nothing known is a break, with its times, in the note and in the line.
    @Test func `a stretch with nothing known read is a break the note says`() async throws {
        var values = SystemValues()
        values.usage = { time in
            let second = time.timeIntervalSince(History.base)
            return second >= -1800 && second < -1700 ? nil : 0.23
        }
        let world = await Self.shown(values: values)
        let note = try #require(world.overview?.cpu?.usage.note)
        #expect(note.breaks == [DateInterval(
            start: Self.base.addingTimeInterval(-1800),
            end: Self.base.addingTimeInterval(-1700)
        )])
        #expect(!note.endsInBreak)
        #expect(world.overview?.memory?.usage.note.breaks.isEmpty == true)
    }

    /// A source that stops without a gap: its value goes to no reading, its line ends in a break that lasts until
    /// now, and the note says so once the chart is worked out again, within a minute.
    @Test func `a source that stops ends in a break that lasts until now`() async throws {
        let world = await Self.shown(stopped: [CPUFacts.source: -30])
        let overview = try #require(world.overview)
        let now = World.start
        #expect(overview.cpu?.usage.now.state(at: now) == .noReading(nil))
        let note = try #require(overview.cpu?.usage.note)
        #expect(note.endsInBreak)
        #expect(note.breaks.last?.start == Self.base.addingTimeInterval(-30))
        #expect(overview.cpu?.usage.history.points.last?.reading == .unknown(.notReported))
        #expect(overview.memory?.usage.note.endsInBreak == false)
    }

    /// A reading that gave nothing is unknown all the way to the view: no value now, an unknown point in the line.
    @Test func `a reading that gave nothing is no reading, never zero`() async throws {
        var values = SystemValues()
        values.share = { time in time >= History.base ? nil : 0.61 }
        let world = await Self.shown(values: values)
        let memory = try #require(world.overview?.memory)
        #expect(memory.usage.now.state(at: World.start) == .noReading(nil))
        // Memory is read 20 µs into the wakeup (`SystemSample.wakeup`).
        let read = Self.base.addingTimeInterval(0.000_02)
        #expect(memory.usage.history.points.last == VitalPoint(time: read, reading: .unknown(.notReported)))
        #expect(memory.usage.history.points.dropLast().last?.reading == .known(0.61))
    }

    /// Each range is the toolbar's, as `ChartRange(_:)` maps it. With no history, each longer chart says so and
    /// shows the sampler's hour; with history it says nothing.
    @Test(arguments: SystemRange.allCases)
    func `each range takes the toolbar's, and says what it cannot draw`(range: SystemRange) async throws {
        let closed = await Self.shown(range: range)
        let overview = try #require(closed.overview)
        #expect(overview.range == ChartRange(range))
        let missing = range == .hour ? nil : MissingHistory(reason: .notOpen, shown: .lastHour)
        #expect(overview.cpu?.usage.note.missingHistory == missing)
        #expect(overview.network?.sent.note.missingHistory == missing)

        let failing = FixtureHistory.known(0.4, through: Self.base)
        await failing.fail(with: .readFailed)
        let failed = await Self.shown(history: .open(failing), range: range)
        let notRead = range == .hour ? nil : MissingHistory(reason: .notRead, shown: .lastHour)
        #expect(failed.overview?.battery?.charge.note.missingHistory == notRead)

        let full = await Self.shown(history: .open(FixtureHistory.known(0.4, through: Self.base)), range: range)
        let note = try #require(full.overview?.cpu?.usage.note)
        #expect(note == ChartNote.none)
        if range != .hour {
            let first = try #require(full.overview?.cpu?.usage.history.points.first)
            #expect(first.time < Self.base.addingTimeInterval(-ChartRange(range).duration + 3600))
        }
    }
}
