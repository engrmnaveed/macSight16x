// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// When System's feed builds the CPU detail, and what it reads for it (docs/engineering/views.md §11.3, §11.4): one
/// model per read of the CPU, the lines drawn on between workings-out, what is published at once and what never is,
/// the store read for its own three lines, and the moves between the two pages with the range kept. A test that waits
/// for something to happen has a limit, so one waiting for what never comes fails.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct CPUDetailFeedTimingTests {
    typealias World = SystemWorld
    static let base = History.base

    static func shown(
        history: VitalsHistoryHandle.State = .closed,
        range: SystemRange = .hour,
        values: SystemValues = SystemValues()
    ) async -> World {
        await CPUDetailFeedTests.shown(history: history, range: range, values: values)
    }

    // MARK: - When it is built

    /// The CPU detail shows the CPU alone, so a wakeup is the CPU's read: one detail per read, and the reads of the
    /// other sources build nothing.
    @Test func `one CPU detail is built per CPU read, and other sources' reads build nothing`() async {
        let world = await Self.shown()
        let built = world.feed.detailsBuilt
        for second in 1 ... 5 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.detailsBuilt == built + 5)
        for sample in SystemSample.wakeup(at: Self.base.addingTimeInterval(5.5), world.values).dropFirst()
            + [SystemSample.battery(at: Self.base.addingTimeInterval(5.5), world.values)]
        {
            await world.feed.take(world.provider.record(sample))
        }
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built + 5)
    }

    /// While the CPU detail is shown nothing claims disk activity, which is then read every five seconds, not every
    /// second: a CPU read alone is a wakeup, built at once, and the sources this page does not show are not waited for.
    @Test func `a CPU read alone is a wakeup of the CPU detail`() async {
        let world = await Self.shown()
        let built = world.feed.detailsBuilt
        for second in 1 ... 3 {
            let time = Self.base.addingTimeInterval(TimeInterval(second))
            let update = await world.provider.record(SystemSample.cpu(at: time, world.values))
            world.clock.set(World.start.addingTimeInterval(TimeInterval(second)))
            world.feed.take(update)
            await world.feed.settle()
            #expect(world.feed.detailsBuilt == built + second)
            #expect(world.detail?.usage.now.series.points.last?.time == time)
        }
    }

    /// At 1 h each line takes each new reading at its wakeup without the charts being worked out again.
    @Test func `the CPU detail's lines reach each new reading without working the charts out again`() async throws {
        var values = SystemValues()
        values.user = { time in time > History.base ? 0.5 : 0.17 }
        let world = await Self.shown(values: values)
        let worked = world.feed.chartsWorkedOut
        for second in 1 ... 10 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.chartsWorkedOut == worked)
        let history = try #require(world.detail?.user.history)
        #expect(history.points.last == VitalPoint(time: Self.base.addingTimeInterval(10), reading: .known(0.5)))
        #expect(history.points.count == 3600)
        #expect(world.detail?.user.now.state(at: World.start.addingTimeInterval(10)) == .value(0.5))
    }

    /// A change of what the CPU can tell, or of its facts, is published at once; another source's builds nothing on
    /// this page, which does not show it.
    @Test func `a change of the CPU's facts is published at once, and another source's builds nothing`() async {
        let world = await Self.shown()
        let built = world.feed.detailsBuilt
        world.feed.take(.factsChanged(CPUFacts.source))
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built + 1)
        world.feed.take(.factsChanged(MemoryFacts.source))
        world.feed.take(.factsChanged(BatteryMetric.source))
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built + 1)
    }

    /// A CPU detail equal to the one shown is built but not published again.
    @Test func `a CPU detail equal to the one shown is not published again`() async {
        let world = await Self.shown()
        let built = world.feed.detailsBuilt
        let published = world.feed.detailsPublished
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built + 1)
        #expect(world.feed.detailsPublished == published)
    }

    /// The store is read for the CPU detail's three lines alone, when shown and at the minute.
    @Test func `the store is read for the CPU detail's lines when shown and once a minute`() async {
        let store = FixtureHistory.known(0.4, through: Self.base.addingTimeInterval(-60))
        let world = await Self.shown(history: .open(store), range: .day)
        #expect(await store.reads == [.minute])
        for second in 1 ... 58 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(await store.reads.count == 1)
        await world.wakeup(at: 59)
        #expect(await store.reads.count == 2)
        #expect(await store.metricsRead.last == Set([CPUMetric.usage, CPUMetric.user, CPUMetric.system].map {
            MetricID($0)
        }))
    }

    // MARK: - Moving between the pages

    /// The range is the section's: the CPU detail opens at the overview's, and the overview comes back at the range
    /// set on the CPU detail.
    @Test func `moving between the pages keeps the range`() async throws {
        let world = await World.make(range: .week)
        await world.record(from: -3599)
        await world.show(.overview)
        #expect(world.overview?.range == .last7Days)
        await world.show(.cpu)
        #expect(world.detail?.range == .last7Days)
        world.feed.setRange(.month)
        await world.feed.settle()
        #expect(world.detail?.range == .last30Days)
        #expect(try CPUDetailFeedTests.lines(of: #require(world.detail)).allSatisfy { !$0.history.points.isEmpty })
        await world.show(.overview)
        #expect(world.overview?.range == .last30Days)
    }

    /// Each page's first model after a move is built at once from what the sampler holds, with its claim: the overview
    /// left builds nothing more, the page come to builds at once.
    @Test func `moving to the CPU detail builds it at once, and the overview no more`() async {
        let world = await SystemFeedTests.shown()
        let overviews = world.feed.overviewsBuilt
        await world.show(.cpu)
        #expect(world.feed.detailsBuilt == 1)
        #expect(await world.provider.attentions.last == VitalsAttention(watched: [CPUFacts.source]))
        await world.wakeup(at: 1)
        #expect(world.feed.overviewsBuilt == overviews)
        await world.show(.overview)
        #expect(world.feed.overviewsBuilt == overviews + 1)
        #expect(await world.provider.attentions.last == VitalsAttention(watched: SystemPresence.overviewSources))
    }

    /// A wakeup's round for the overview under way when the CPU detail is opened publishes no overview: the next model
    /// is the CPU detail's.
    @Test func `a round under way when the page changes publishes nothing for the page left`() async {
        let world = await SystemFeedTests.shown()
        let published = world.feed.overviewsPublished
        await world.provider.hold()
        var updates: [VitalsUpdate] = []
        for sample in world.samples(at: 1) {
            await updates.append(world.provider.record(sample))
        }
        world.clock.set(World.start.addingTimeInterval(1))
        for update in updates {
            world.feed.take(update)
        }
        await world.provider.waitUntilHeld()
        world.feed.setPage(.cpu)
        await world.provider.release()
        await world.feed.settle()
        #expect(world.feed.overviewsPublished == published)
        #expect(world.detail?.now == World.start.addingTimeInterval(1))
    }
}
