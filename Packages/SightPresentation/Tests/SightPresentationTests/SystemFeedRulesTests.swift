// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Rules of System's feed that the review of M1-13 C could break with every other test passing (ruling Z9), each with
/// a test of its own: what is published at once and what never is, and what is read again when.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct SystemFeedRulesTests {
    typealias World = SystemWorld
    static let base = History.base

    // MARK: - What is published

    /// A change of what a shown source can tell, or of its facts, is published at once, for every source the overview
    /// shows and not only the processor's (F4).
    @Test(arguments: SystemPresence.overviewSources.subtracting([CPUFacts.source]).sorted { $0.text < $1.text })
    func `a change of facts of a shown source other than the CPU is published at once`(source: MetricSourceID) async {
        let world = await SystemFeedTests.shown()
        let built = world.feed.overviewsBuilt
        world.feed.take(.factsChanged(source))
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built + 1)
    }

    @Test func `the battery becoming unavailable is published at once`() async throws {
        let world = await SystemFeedTests.shown()
        let update = await world.provider.set(.unavailable(.interfaceMissing), of: BatteryMetric.source)
        world.feed.take(update)
        await world.feed.settle()
        let battery = try #require(world.overview?.battery)
        #expect(battery.charge.now.availability == .unavailable(.notSupportedBySystem))
    }

    /// A wakeup's round under way when the range changes builds nothing for the old range: the next overview is the
    /// new range's, and the only one published (F5).
    @Test func `no overview for the old range is published once the range changes`() async {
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
        world.feed.setRange(.day)
        await world.provider.release()
        await world.feed.settle()
        #expect(world.overview?.range == .last24Hours)
        #expect(world.feed.overviewsPublished == published + 1)
    }

    /// An overview equal to the one shown is built but not published again (F6).
    @Test func `an overview equal to the one shown is not published again`() async {
        let world = await SystemFeedTests.shown()
        let built = world.feed.overviewsBuilt
        let published = world.feed.overviewsPublished
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built + 1)
        #expect(world.feed.overviewsPublished == published)
    }

    /// The toolbar giving the range the charts have already does nothing (X3).
    @Test func `setting the same range again does nothing`() async {
        let world = await SystemFeedTests.shown(range: .week)
        let built = world.feed.overviewsBuilt
        let worked = world.feed.chartsWorkedOut
        world.feed.setRange(.week)
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built)
        #expect(world.feed.chartsWorkedOut == worked)
    }

    // MARK: - What is read again

    /// Between workings-out each line is read only from its newest kept point; at the minute the whole hour is read
    /// again (F14).
    @Test func `the whole hour is read again at the minute`() async {
        let world = await SystemFeedTests.shown()
        let usage = MetricID(CPUMetric.usage)
        await world.provider.forgetPointReads()
        for second in 1 ... 58 {
            await world.wakeup(at: TimeInterval(second))
        }
        let between = await world.provider.pointReads.filter { $0.metric == usage }
        #expect(between.count == 58)
        #expect(between.allSatisfy { $0.since >= Self.base })
        await world.provider.forgetPointReads()
        await world.wakeup(at: 59)
        let whole = World.start.addingTimeInterval(59 - 3600)
        #expect(await world.provider.pointReads.filter { $0.metric == usage }.map(\.since) == [whole])
    }

    /// A gap recorded between two workings-out breaks the hour's line at the next wakeup: gaps are read whole each time
    /// (T2).
    @Test func `a gap recorded between workings-out breaks the line at the next wakeup`() async throws {
        var world = await SystemFeedTests.shown()
        for second in 1 ... 3 {
            await world.wakeup(at: TimeInterval(second))
        }
        let gap = try #require(ObservationGap(
            from: Self.base.addingTimeInterval(4),
            to: Self.base.addingTimeInterval(7),
            reason: .sourceFailed
        ))
        await world.feed.take(world.provider.record(gap, of: CPUFacts.source))
        world.stopped = [CPUFacts.source: 3]
        for second in 4 ... 6 {
            await world.wakeup(at: TimeInterval(second))
        }
        world.stopped = [:]
        await world.wakeup(at: 7)
        let usage = try #require(world.overview?.cpu?.usage)
        #expect(world.feed.chartsWorkedOut == 1)
        let now = World.start.addingTimeInterval(7)
        let lines = VitalMetric(unit: .fraction, availability: .available, series: usage.history)
            .lines(in: ChartRange.lastHour.window(endingAt: now))
        #expect(lines.count == 2)
        #expect(lines.last?.first?.time == Self.base.addingTimeInterval(7))
        #expect(usage.history.gaps.contains(gap))
    }
}
