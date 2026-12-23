// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The CPU detail's feed against the clock and the age of the per-process pass (docs/engineering/views.md §11.4,
/// §11.5), under the rules the overview's keeps: the Mac's clock set back, readings dated after its "now", the view's
/// refresh when the sampler does not wake, and a table that is "right now" only while its pass is.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct CPUDetailFeedClockTests {
    typealias World = SystemWorld
    static let base = History.base

    /// Every series a CPU detail holds: each line's value now and its chart, each core and each load average.
    static func series(of detail: CPUDetail) -> [VitalSeries] {
        CPUDetailFeedTests.lines(of: detail).flatMap { [$0.now.series, $0.history] }
            + detail.cores.map(\.series) + detail.loadAverages.map(\.series)
    }

    /// A world whose sampler keeps time order as its ring does, with the hour recorded at one user time, the CPU
    /// detail shown.
    static func shownInTimeOrder(user: Double) async -> World {
        var values = SystemValues()
        values.user = { _ in user }
        let world = await World.make(values: values, keepsTimeOrder: true)
        await world.record(from: -3599)
        await world.show(.cpu)
        return world
    }

    // MARK: - The clock set back

    /// The review's smallest sequence on this page: the hour read at 0.30, the clock set back half an hour, then 0.90
    /// every second. The value and the line show 0.90 from the next wakeup on, not the old reading at that time.
    @Test func `with the clock set back half an hour, the next wakeup shows what was read since`() async throws {
        var world = await Self.shownInTimeOrder(user: 0.30)
        #expect(world.detail?.user.now.state(at: World.start) == .value(0.30))
        world.values.user = { _ in 0.90 }
        for second in [-1799.0, -1798, -1797] {
            await world.wakeup(at: second)
            let now = World.start.addingTimeInterval(second)
            let user = try #require(world.detail?.user)
            #expect(user.now.state(at: now) == .value(0.90), "\(second)")
            #expect(user.history.points.last == History.point(second, 0.90), "\(second)")
            #expect(user.history.points.allSatisfy { $0.time <= now }, "\(second)")
        }
    }

    /// Set back by less than a reading's interval: "now" is earlier than the charts' last working-out, so they are
    /// worked out again.
    @Test func `with now before the charts' last working-out, they are worked out again`() async {
        let world = await Self.shownInTimeOrder(user: 0.30)
        let worked = world.feed.chartsWorkedOut
        let update = await world.provider.record(SystemSample.cpu(at: Self.base.addingTimeInterval(0.1), world.values))
        world.clock.set(Self.base.addingTimeInterval(0.2))
        world.feed.take(update)
        await world.feed.settle()
        #expect(world.feed.chartsWorkedOut == worked + 1)
        #expect(world.detail?.user.history.points.last == History.point(0.1, 0.30))
    }

    // MARK: - Nothing after now

    /// A CPU detail built while the next read is being recorded uses none of it: not in a line, a core or a load
    /// average, at a wakeup and when the charts are worked out.
    @Test func `a CPU detail uses no reading dated after its now`() async throws {
        let world = await CPUDetailFeedTests.shown()
        let update = await world.provider.record(SystemSample.cpu(at: Self.base.addingTimeInterval(1), world.values))
        world.feed.take(update)
        await world.feed.settle()
        let taken = try #require(world.detail)
        #expect(taken.now == World.start)
        #expect(Self.series(of: taken).allSatisfy { series in series.points.allSatisfy { $0.time <= taken.now } })
        #expect(taken.cores.allSatisfy { $0.series.points.last?.time == Self.base })
        world.feed.setRange(.day)
        await world.feed.settle()
        let worked = try #require(world.detail)
        #expect(Self.series(of: worked).allSatisfy { series in series.points.allSatisfy { $0.time <= worked.now } })
    }

    /// A core is one only by a reading dated by now: before any core is read, the first read, recorded while a detail
    /// is built, makes no core in it; the next detail, once now has reached that read, has them all.
    @Test func `a core read only after now is not one yet`() async throws {
        let world = await World.make()
        await world.show(.cpu)
        #expect(world.detail?.cores.isEmpty == true)
        await world.provider.record(SystemSample.cpu(at: Self.base.addingTimeInterval(1), world.values))
        world.feed.refresh()
        await world.feed.settle()
        let early = try #require(world.detail)
        #expect(early.now == World.start)
        #expect(early.cores.isEmpty)
        world.clock.set(World.start.addingTimeInterval(1))
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.detail?.cores.count == SystemValues.coreShares.count)
    }

    /// The limit the plan accepts: a core that stops being read keeps its place, with no reading, for the hour, so
    /// for that hour the bars can outnumber the core count.
    @Test func `a core that stops being read keeps its place for the hour`() async throws {
        var values = SystemValues()
        values.cores = { time in
            time < History.base.addingTimeInterval(-1800) ? SystemValues.coreShares + [0.5] : SystemValues.coreShares
        }
        let world = await World.make(values: values)
        await world.record(from: -3599)
        await world.show(.cpu)
        let detail = try #require(world.detail)
        #expect(detail.cores.count == SystemValues.coreShares.count + 1)
        #expect(detail.coreCount == .known(SystemValues.coreShares.count))
        #expect(detail.cores.last?.series.points.isEmpty == true)
        #expect(detail.cores.dropLast().allSatisfy { $0.series.points.last?.time == Self.base })
    }

    // MARK: - The view's refresh

    /// With the sampler not waking, the view's refresh works the charts out again, so a note is never older than a
    /// minute: a refresh 58 seconds after the page was shown says every line ends in a break.
    @Test func `a refresh works the CPU detail's charts out again, whether or not the sampler wakes`() async throws {
        let world = await CPUDetailFeedTests.shown()
        let worked = world.feed.chartsWorkedOut
        world.clock.set(World.start.addingTimeInterval(58))
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.chartsWorkedOut == worked + 1)
        let detail = try #require(world.detail)
        #expect(detail.now == World.start.addingTimeInterval(58))
        for line in CPUDetailFeedTests.lines(of: detail) {
            #expect(line.note.endsInBreak)
            #expect(line.note.breaks.last?.start == Self.base)
        }
    }

    // MARK: - The table's age

    /// The table stands for now for three of the per-process sampler's intervals, then reads as not reported until the
    /// next pass.
    @Test func `the CPU detail's table stands for now for three of its sampler's intervals`() async {
        let world = await CPUDetailFeedTests.shown()
        await world.pass(SystemSnapshots.calmPass(at: World.start))
        for second in 1 ... 6 {
            await world.wakeup(at: TimeInterval(second))
            #expect(Self.tableIsKnown(world.detail), "\(second) s after the pass")
        }
        await world.wakeup(at: 7)
        #expect(world.detail?.topUsers == .unknown(.notReported))
        await world.pass(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(7)))
        #expect(Self.tableIsKnown(world.detail))
    }

    /// Shown again 20 seconds later, the last pass is too old to stand for now: the table waits for a fresh one.
    @Test func `shown again, the CPU detail's table waits for the first fresh pass`() async {
        let world = await CPUDetailFeedTests.shown()
        await world.pass(SystemSnapshots.calmPass(at: World.start))
        world.feed.setPage(nil)
        world.clock.set(World.start.addingTimeInterval(20))
        await world.show(.cpu)
        #expect(world.detail?.now == World.start.addingTimeInterval(20))
        #expect(world.detail?.topUsers == .unknown(.notReported))
        await world.pass(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(20)))
        #expect(Self.tableIsKnown(world.detail))
    }

    /// A recent pass that exists when the CPU detail is shown, as when the person comes to it from the overview, is in
    /// its first model.
    @Test func `the first CPU detail uses a recent pass that exists`() async {
        let world = await SystemFeedTests.shown()
        await world.pass(SystemSnapshots.calmPass(at: World.start))
        await world.show(.cpu)
        #expect(world.feed.detailsPublished == 1)
        #expect(Self.tableIsKnown(world.detail))
    }

    static func tableIsKnown(_ detail: CPUDetail?) -> Bool {
        if case .known? = detail?.topUsers {
            return true
        }
        return false
    }
}
