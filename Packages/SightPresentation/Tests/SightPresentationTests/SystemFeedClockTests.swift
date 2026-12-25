// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's feed against the clock (docs/engineering/views.md §11.4): the Mac's clock set back while System is shown,
/// readings dated after an overview's "now", and the view's refresh when the sampler does not wake.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedClockTests {
    typealias World = SystemWorld
    static let base = History.base

    /// Every series an overview holds: each line's value now and its chart, the load and the free space.
    static func series(of overview: SystemOverview) -> [VitalSeries] {
        let lines = [
            overview.cpu?.usage, overview.memory?.usage, overview.network?.received, overview.network?.sent,
            overview.disk?.read, overview.disk?.write, overview.battery?.charge,
        ].compactMap(\.self)
        return lines.flatMap { [$0.now.series, $0.history] }
            + [overview.cpu?.load.series, overview.disk?.free.series].compactMap(\.self)
    }

    /// A world whose sampler keeps time order as its ring does, with the hour recorded at one CPU value, shown.
    static func shownInTimeOrder(usage: Double) async -> World {
        var values = SystemValues()
        values.usage = { _ in usage }
        let world = await World.make(values: values, keepsTimeOrder: true)
        await world.record(from: -3599)
        await world.show()
        return world
    }

    // MARK: - The clock set back

    /// The review's smallest sequence: System at 1 h with an hour read at 0.30, the clock set back half an hour, then
    /// 0.90 every second. The sampler's ring drops what it held from the time that repeats; the headline and the line
    /// show 0.90 from the next wakeup on, not the old reading at that time of the clock.
    @Test func `with the clock set back half an hour, the next wakeup shows what was read since`() async throws {
        var world = await Self.shownInTimeOrder(usage: 0.30)
        #expect(world.overview?.cpu?.usage.now.state(at: World.start) == .value(0.30))
        world.values.usage = { _ in 0.90 }
        for second in [-1799.0, -1798, -1797] {
            await world.wakeup(at: second)
            let now = World.start.addingTimeInterval(second)
            let usage = try #require(world.overview?.cpu?.usage)
            #expect(usage.now.state(at: now) == .value(0.90), "\(second)")
            #expect(usage.history.points.last == History.point(second, 0.90), "\(second)")
            #expect(usage.history.points.allSatisfy { $0.time <= now }, "\(second)")
        }
    }

    /// Set back by less than a reading's interval, the sampler drops nothing, but "now" is earlier than the charts'
    /// last working-out: they are worked out again, and the new reading is drawn.
    @Test func `with now before the charts' last working-out, they are worked out again`() async throws {
        let world = await Self.shownInTimeOrder(usage: 0.30)
        let worked = world.feed.chartsWorkedOut
        var updates: [VitalsUpdate] = []
        for sample in SystemSample.wakeup(at: Self.base.addingTimeInterval(0.1), world.values) {
            await updates.append(world.provider.record(sample))
        }
        world.clock.set(Self.base.addingTimeInterval(0.2))
        for update in updates {
            world.feed.take(update)
        }
        await world.feed.settle()
        #expect(world.feed.chartsWorkedOut == worked + 1)
        let history = try #require(world.overview?.cpu?.usage.history)
        #expect(history.points.last == History.point(0.1, 0.30))
    }

    /// Set back to a time after the charts' last working-out but before the newest reading kept: the sampler's newest
    /// point is older than the newest kept, so the hour is read again, and the value now is the new reading.
    @Test func `with the sampler's newest reading older than the newest kept, the hour is read again`() async throws {
        var world = await Self.shownInTimeOrder(usage: 0.30)
        for second in 1 ... 10 {
            await world.wakeup(at: TimeInterval(second))
        }
        world.values.usage = { _ in 0.90 }
        await world.wakeup(at: 5)
        let usage = try #require(world.overview?.cpu?.usage)
        #expect(usage.now.state(at: World.start.addingTimeInterval(5)) == .value(0.90))
        #expect(usage.history.points.last == History.point(5, 0.90))
        #expect(usage.history.points.filter { $0.time > Self.base.addingTimeInterval(5) }.isEmpty)
    }

    // MARK: - Nothing after now

    /// An overview built while the next wakeup is being recorded: those reads are dated after its "now", and nothing
    /// in it uses them, at a wakeup and when the charts are worked out.
    @Test func `an overview uses no reading dated after its now`() async throws {
        let world = await SystemFeedTests.shown()
        let next = Self.base.addingTimeInterval(1)
        var updates: [VitalsUpdate] = []
        for sample in SystemSample.wakeup(at: next, world.values) + [
            SystemSample.battery(at: next, world.values), SystemSample.disk(at: next),
        ] {
            await updates.append(world.provider.record(sample))
        }
        for update in updates {
            world.feed.take(update)
        }
        await world.feed.settle()
        let taken = try #require(world.overview)
        #expect(taken.now == World.start)
        #expect(Self.series(of: taken).allSatisfy { series in series.points.allSatisfy { $0.time <= taken.now } })
        #expect(taken.cpu?.usage.now.series.points.last?.time == Self.base)
        world.feed.setRange(.day)
        await world.feed.settle()
        let worked = try #require(world.overview)
        #expect(Self.series(of: worked).allSatisfy { series in series.points.allSatisfy { $0.time <= worked.now } })
    }

    // MARK: - The view's refresh

    /// With the sampler not waking, the view's refresh works the charts out again, so a note is never older than a
    /// minute while System is shown: a refresh 58 seconds after it was shown says the stopped sources end in a break.
    @Test func `a refresh works the charts out again, whether or not the sampler wakes`() async throws {
        let world = await SystemFeedTests.shown()
        let worked = world.feed.chartsWorkedOut
        world.clock.set(World.start.addingTimeInterval(58))
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.chartsWorkedOut == worked + 1)
        let note = try #require(world.overview?.cpu?.usage.note)
        #expect(note.endsInBreak)
        #expect(note.breaks.last?.start == Self.base)
    }
}
