// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's feed for the CPU detail (B17) over a scripted sampler, a store fixture and a scripted per-process provider
/// (docs/engineering/views.md §11): what the detail is handed for each state, and that only the page that can be seen
/// is built; when it is built is `CPUDetailFeedTimingTests`. A test that waits for something to happen has a limit, so
/// one waiting for what never comes fails.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct CPUDetailFeedTests {
    typealias World = SystemWorld
    static let base = History.base

    /// A world with the sampler's whole hour recorded up to now, the CPU detail shown.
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
        await world.show(.cpu)
        return world
    }

    /// The detail's three lines: usage, user and system time.
    static func lines(of detail: CPUDetail) -> [SystemMetricLine] {
        [detail.usage, detail.user, detail.system]
    }

    // MARK: - Only the page that can be seen

    /// The overview shown builds no CPU detail, and the CPU detail shown builds no overview: a page that cannot be
    /// seen costs nothing.
    @Test func `only the page that can be seen is built`() async {
        let world = await World.make()
        await world.record(from: -60)
        await world.show(.overview)
        await world.wakeup(at: 1)
        #expect(world.detail == nil)
        #expect(world.feed.detailsBuilt == 0)
        let overviews = world.feed.overviewsBuilt
        await world.show(.cpu)
        await world.wakeup(at: 2)
        #expect(world.detail?.now == World.start.addingTimeInterval(2))
        #expect(world.feed.overviewsBuilt == overviews)
        #expect(world.feed.detailsBuilt == 2)
    }

    /// Hidden, it stops listening: nothing is built at a wakeup or a refresh, and the last detail is kept to show
    /// again.
    @Test func `hidden, the CPU detail builds nothing and stops listening`() async {
        let world = await Self.shown()
        let built = world.feed.detailsBuilt
        world.feed.setPage(nil)
        await world.wakeup(at: 1)
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built)
        #expect(world.detail != nil)
        await world.processes?.waitUntilNoSubscribers()
        #expect(await world.processes?.subscribers == 0)
    }

    /// Closed with the window, it lets both pages' models go and publishes nothing more (NFR-2).
    @Test func `closed, the CPU detail is let go and nothing more is published`() async {
        let world = await Self.shown()
        world.feed.close()
        await world.wakeup(at: 1)
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.detail == nil)
        #expect(world.overview == nil)
    }

    /// With the displays asleep for five minutes while the sampler still wakes, no page can be seen, so nothing is
    /// built; when they wake, the CPU detail is built again at once.
    @Test func `while the displays sleep the CPU detail builds nothing, and builds again when they wake`() async {
        let world = await Self.shown()
        var presence = SystemPresence(windowIsOpen: true, route: .cpu)
        presence.visibility = MeterVisibility(screensAreAwake: false)
        world.board.setVisibility(presence.visibility)
        world.feed.setPage(presence.page)
        let built = world.feed.detailsBuilt
        for second in stride(from: 5, through: 300, by: 5) {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.detailsBuilt == built)
        presence.visibility = MeterVisibility()
        world.board.setVisibility(presence.visibility)
        await world.show(presence.page ?? .overview)
        #expect(world.feed.detailsBuilt == built + 1)
        #expect(world.detail?.now == World.start.addingTimeInterval(300))
    }

    // MARK: - What the view is handed

    /// The copy guide's sample values, read through the provider: usage, user and system time, each core, the load
    /// averages, the core count and the boot time; the table not read yet before the first pass.
    @Test func `the first CPU detail is built as it is shown, from the sampler's readings`() async throws {
        let world = await Self.shown()
        let detail = try #require(world.detail)
        let now = World.start
        #expect(detail.now == now)
        #expect(detail.range == .lastHour)
        #expect(detail.usage.now.state(at: now) == .value(0.23))
        #expect(detail.user.now.state(at: now) == .value(0.17))
        #expect(detail.system.now.state(at: now) == .value(0.06))
        #expect(detail.cores.map { $0.state(at: now) } == SystemValues.coreShares.compactMap(\.self).map { .value($0) })
        #expect(detail.loadAverages.map { $0.state(at: now) } == [.value(2.41), .value(2.18), .value(1.96)])
        #expect(detail.loadAverages.allSatisfy { $0.unit == .load })
        #expect(detail.coreCount == .known(12))
        #expect(detail.bootTime == .known(SystemTable.bootTime))
        #expect(detail.topUsers == .unknown(.notReported))
        #expect(!detail.isCollecting)
        for line in Self.lines(of: detail) {
            #expect(line.note == ChartNote.none)
            #expect(line.history.points.count == 3600)
            #expect(line.now.unit == .fraction)
        }
    }

    /// The cores are in the kernel's order, one for each the sampler has read (the eleventh after the tenth, not after
    /// the second); one with no reading now says it has none, never zero.
    @Test func `each core is in the kernel's order, and one with no reading now has none`() async throws {
        var values = SystemValues()
        values.cores = { time in
            var shares = SystemValues.coreShares
            shares[3] = time >= History.base ? nil : 0.12
            return shares
        }
        let world = await Self.shown(values: values)
        let detail = try #require(world.detail)
        let now = World.start
        #expect(detail.cores.count == 12)
        #expect(detail.cores[3].state(at: now) == .noReading(nil))
        #expect(detail.cores[2].state(at: now) == .value(0.10))
        #expect(detail.cores[10].state(at: now) == .value(0.44))
        #expect(detail.cores[11].state(at: now) == .value(0.41))
    }

    /// Before the sampler has read a core there are none, which the view reads as not read yet, never as "0 cores";
    /// with the CPU's facts not read yet, the count and the boot time are not known either.
    @Test func `before anything is read there are no cores, and facts not read yet are not known`() async throws {
        let world = await World.make()
        await world.provider.setFacts(of: CPUFacts.source, unknown: .notReported)
        await world.show(.cpu)
        let detail = try #require(world.detail)
        #expect(detail.cores.isEmpty)
        #expect(detail.coreCount == .unknown(.notReported))
        #expect(detail.bootTime == .unknown(.notReported))
        #expect(detail.usage.now.state(at: World.start) == .notReadYet)
    }

    /// More cores than the detail draws: the feed reads no more than it can show.
    @Test func `the feed reads at most the cores the detail draws`() async throws {
        var values = SystemValues()
        values.cores = { _ in (0 ..< 130).map { Double($0) / 200 } }
        let world = await Self.shown(values: values, from: -10)
        await world.provider.forgetPointReads()
        await world.wakeup(at: 1)
        let detail = try #require(world.detail)
        #expect(detail.cores.count == CPUDetail.maximumCores)
        #expect(detail.cores.last?.state(at: World.start.addingTimeInterval(1)) == .value(127.0 / 200))
        let coreReads = await world.provider.pointReads.filter { $0.metric.name == CPUMetric.coreUsage }
        #expect(coreReads.count == CPUDetail.maximumCores)
    }

    @Test func `with no per-process provider the CPU detail has no table`() async throws {
        let world = await World.make(processes: false)
        await world.record(from: -60)
        await world.show(.cpu)
        let detail = try #require(world.detail)
        #expect(detail.topUsers == nil)
    }

    @Test func `each pass of the per-process sampler gives the CPU detail its table`() async throws {
        let world = await Self.shown()
        await world.pass(SystemSnapshots.calm)
        let detail = try #require(world.detail)
        guard case let .known(table)? = detail.topUsers else {
            Issue.record("The table is known after a pass")
            return
        }
        #expect(table.rows.count == 5)
        #expect(table.rows.first?.cpu == .known(1.5 / 12))
    }

    /// The CPU stops being read without a gap: every figure goes to no reading and each line ends in a break that lasts
    /// until now, as the overview's do.
    @Test func `the CPU stopping ends every line in a break and every figure in no reading`() async throws {
        let world = await Self.shown(stopped: [CPUFacts.source: -30])
        let detail = try #require(world.detail)
        let now = World.start
        for line in Self.lines(of: detail) {
            #expect(line.now.state(at: now) == .noReading(nil))
            #expect(line.note.endsInBreak)
            #expect(line.note.breaks.last?.start == Self.base.addingTimeInterval(-30))
        }
        #expect(detail.cores.allSatisfy { $0.state(at: now) == .noReading(nil) })
        #expect(detail.loadAverages.allSatisfy { $0.state(at: now) == .noReading(nil) })
    }

    /// A CPU not in the provider's list cannot read: unavailable, never loading; one in it that has not answered is
    /// drawn loading.
    @Test func `without the CPU among the provider's sources the detail cannot read, and before it answers it loads`()
        async throws
    {
        var table = SystemTable.laptop
        table[CPUFacts.source] = nil
        let absent = await World.make(table: table, sources: Set(table.keys))
        await absent.show(.cpu)
        let unread = try #require(absent.detail)
        for line in Self.lines(of: unread) {
            #expect(line.now.availability == .unavailable(nil))
        }
        #expect(unread.loadAverages.count == 3)
        #expect(unread.loadAverages.allSatisfy { $0.availability == .unavailable(nil) })
        #expect(unread.cores.isEmpty)
        #expect(unread.coreCount == .unknown(.notCovered))
        #expect(unread.bootTime == .unknown(.notCovered))

        let notAnswered = await World.make(table: table, sources: Set(SystemTable.laptop.keys))
        await notAnswered.show(.cpu)
        let loading = try #require(notAnswered.detail)
        for line in Self.lines(of: loading) {
            #expect(line.now.availability == .notAnsweredYet)
        }
    }

    /// F7, empty: a first run, five minutes of readings and a store that holds nothing yet.
    @Test(arguments: [SystemRange.hour, .day])
    func `a first run is collecting, and each line says since when it has recorded`(range: SystemRange) async throws {
        let store = FixtureHistory(recordedThrough: nil)
        let world = await Self.shown(history: .open(store), range: range, from: -299)
        let detail = try #require(world.detail)
        #expect(detail.isCollecting)
        for line in Self.lines(of: detail) {
            #expect(line.note.recordedSince == Self.base.addingTimeInterval(-299))
            #expect(line.note.missingHistory == nil)
        }
        #expect(await store.reads.count == 1)
    }

    /// Each range is the toolbar's. With no history each longer chart says so and shows the sampler's hour; after a
    /// failed read it says that; with history it says nothing.
    @Test(arguments: SystemRange.allCases)
    func `each range of the CPU detail says what it cannot draw`(range: SystemRange) async throws {
        let closed = await Self.shown(range: range)
        let detail = try #require(closed.detail)
        #expect(detail.range == ChartRange(range))
        let missing = range == .hour ? nil : MissingHistory(reason: .notOpen, shown: .lastHour)
        #expect(Self.lines(of: detail).allSatisfy { $0.note.missingHistory == missing })

        let failing = FixtureHistory.known(0.4, through: Self.base)
        await failing.fail(with: .readFailed)
        let failed = await Self.shown(history: .open(failing), range: range)
        let notRead = range == .hour ? nil : MissingHistory(reason: .notRead, shown: .lastHour)
        #expect(try Self.lines(of: #require(failed.detail)).allSatisfy { $0.note.missingHistory == notRead })

        let full = await Self.shown(history: .open(FixtureHistory.known(0.4, through: Self.base)), range: range)
        let worked = try #require(full.detail)
        for line in Self.lines(of: worked) {
            #expect(line.note == ChartNote.none)
            if range != .hour {
                let first = try #require(line.history.points.first)
                #expect(first.time < Self.base.addingTimeInterval(-ChartRange(range).duration + 3600))
            }
        }
    }

    /// The count beside the big number is the logical cores', one for each bar, not the physical cores'.
    @Test func `the core count is the logical cores'`() async throws {
        let world = await World.make()
        await world.provider.set(facts: CPUFacts(
            physicalCores: .known(6),
            logicalCores: .known(12),
            levels: .unknown(.notReported),
            bootTime: .unknown(.notCovered)
        ))
        await world.record(from: -10)
        await world.show(.cpu)
        let detail = try #require(world.detail)
        #expect(detail.coreCount == .known(12))
        #expect(detail.bootTime == .unknown(.notCovered))
    }
}
