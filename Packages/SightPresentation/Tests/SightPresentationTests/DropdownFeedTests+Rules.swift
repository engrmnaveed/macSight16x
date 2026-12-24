// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The feed's rules that a change could break unseen, each with a test of its own (docs/engineering/views.md §6.7):
/// the guards on a model built for a route that was left and on the timer while a route's first model is built, the
/// claim made at once on going back, the hour read again when the clock is set back, the list made again when its
/// pass or the core count changes, an equal model not assigned again, the CPU list waiting for the core count, and a
/// gap that begins after "now".
extension DropdownFeedTests {
    // MARK: - Guards

    /// A dropdown's model whose build is inside its readings when the route goes back is not published: the route
    /// stays the strip, and the timer still builds it.
    @Test func `a dropdown's model left while its readings are read is not published, and the strip still builds`()
        async
    {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold(.metrics)
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        // The strip reads no list of a source's metrics, so going back is not held.
        await world.feed.back()
        await world.provider.release()
        await showing.value
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdown == nil)
        #expect(world.feed.dropdownsPublished == 0)
        let built = world.feed.modelsBuilt
        await world.feed.refresh()
        #expect(world.feed.modelsBuilt == built + 1)
    }

    /// While a dropdown's first model is built, the timer builds nothing: not the strip, which is still shown.
    @Test func `the timer builds nothing while a route's first model is being built`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold(.metrics)
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        let built = world.feed.modelsBuilt
        await world.feed.refresh()
        #expect(world.feed.modelsBuilt == built)
        await world.provider.release()
        await showing.value
        #expect(world.feed.route == .dropdown(.cpu))
    }

    /// Going back while a dropdown's first model is built: the strip's model is built once in the new generation, by
    /// going back, and not a second time by the timer while that build is under way.
    @Test func `going back during a dropdown's first build, the strip is built once`() async {
        let world = await Self.world()
        await world.feed.open()
        let built = world.feed.modelsBuilt
        await world.provider.hold()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        // Run in this order on the main actor: going back starts its build, then the timer's tick comes.
        let going = Task { await world.feed.back() }
        let ticking = Task { await world.feed.refresh() }
        await world.provider.release()
        await showing.value
        await going.value
        await ticking.value
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdownsPublished == 0)
        #expect(world.feed.modelsBuilt == built + 1)
    }

    /// Going back claims the strip's sources at once, before the strip's first model is built: the process list is
    /// released while that build waits.
    @Test func `going back releases the process list at once`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.cpu)
        #expect(world.board.wanted.processes)
        await world.provider.hold()
        let going = Task { await world.feed.back() }
        await world.provider.waitUntilHeld()
        #expect(!world.board.wanted.processes)
        #expect(world.board.wanted.vitals == VitalsAttention(watched: GlanceAttentionTests.withBattery))
        await world.provider.release()
        await going.value
    }

    // MARK: - What is read again

    /// The Mac's clock set back half a minute: the sampler drops its points from the time that repeats, so the next
    /// build finds nothing at or after the newest point kept and reads the hour again.
    @Test func `the hour is read again when the clock is set back`() async throws {
        let world = await Self.world(keepsTimeOrder: true)
        await world.feed.open()
        await world.feed.show(.cpu)
        let back = Self.now.addingTimeInterval(-30)
        await world.provider.record(SystemSample.cpu(at: back, SystemValues(user: { _ in 0.5 })))
        world.clock.set(back.addingTimeInterval(0.5))
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        let reads = await world.provider.pointReads.filter { $0.metric == MetricID(CPUMetric.user) }
        #expect(reads.map(\.since) == [Self.now, back.addingTimeInterval(0.5 - 3660)])
        let model = try #require(Self.cpu(world.feed))
        #expect(model.user.series.points.count == 31)
        #expect(model.user.series.points.last?.reading == .known(0.5))
    }

    /// The lines keep the hour and the minute before it (`DropdownTails.kept`), so a chart whose "now" is stepped back
    /// still starts from a reading before its left edge, and its first points do not change from second to second.
    @Test func `the lines keep a minute before the hour, and let older points go`() async throws {
        let world = await Self.world(first: -3700)
        await world.feed.open()
        await world.feed.show(.cpu)
        var model = try #require(Self.cpu(world.feed))
        #expect(model.user.series.points.first?.time == Self.now.addingTimeInterval(-3660))
        await world.provider.record(Self.samples(from: 1, to: 30))
        world.clock.set(Self.now.addingTimeInterval(30.5))
        await world.feed.refresh()
        model = try #require(Self.cpu(world.feed))
        #expect(model.user.series.points.first?.time == Self.now.addingTimeInterval(-3629))
        #expect(model.user.series.points.last?.time == Self.now.addingTimeInterval(30))
    }

    /// The top users carry the time of the pass they come from, which their bars compare at, so the bars change with
    /// the list and not every second; with no list, no time.
    @Test func `the top users carry the time of their pass`() async {
        let world = await Self.world()
        let pass = Self.now.addingTimeInterval(-4)
        await world.processes.publish(SystemSnapshots.calmPass(at: pass))
        await world.feed.open()
        await world.feed.show(.cpu)
        #expect(Self.cpu(world.feed)?.topUsersTime == pass)
        await world.feed.show(.memory)
        #expect(Self.memory(world.feed)?.topUsersTime == pass)
        // Seven seconds old: the list no longer stands for now, and has no time.
        world.clock.set(Self.now.addingTimeInterval(3))
        await world.feed.refresh()
        #expect(Self.memory(world.feed)?.topUsers == .unknown(.notReported))
        #expect(Self.memory(world.feed)?.topUsersTime == nil)
    }

    /// The list is made again when a new pass comes and when the core count changes, not kept from the first pass.
    @Test func `the top users follow a new pass and a new core count`() async {
        let world = await Self.world()
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.cpu)
        guard case let .known(first)? = Self.cpu(world.feed)?.topUsers else {
            Issue.record("The first pass stands for now")
            return
        }
        #expect(first.rows.first.map { SystemDemoTests.name($0.name) } == "Xcode")
        let solo = SystemSnapshots.snapshot(
            [[SystemSnapshots.process(3, "solo", app: nil, cpu: .known(0.9))]],
            at: Self.now.addingTimeInterval(1)
        )
        await world.processes.publish(solo)
        world.clock.set(Self.now.addingTimeInterval(1.5))
        await world.feed.refresh()
        guard case let .known(next)? = Self.cpu(world.feed)?.topUsers else {
            Issue.record("The new pass stands for now")
            return
        }
        #expect(next.rows.map { SystemDemoTests.name($0.name) } == ["solo"])
        #expect(next.rows.first?.figure == 0.9 / 12)
        await world.provider.set(facts: CPUFacts(
            physicalCores: .known(6),
            logicalCores: .known(6),
            levels: .unknown(.notReported),
            bootTime: .known(SystemTable.bootTime)
        ))
        await world.feed.refresh()
        guard case let .known(fewer)? = Self.cpu(world.feed)?.topUsers else {
            Issue.record("The pass still stands for now")
            return
        }
        #expect(fewer.rows.first?.figure == 0.9 / 6)
    }

    @Test func `an equal dropdown model is not assigned again`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.cpu)
        await world.feed.refresh()
        await world.feed.refresh()
        #expect(world.feed.dropdownsBuilt == 3)
        #expect(world.feed.dropdownsPublished == 1)
    }

    /// The CPU list is a share of the Mac's cores: before the core count is read it is not read yet, never ranked as
    /// if the Mac had one core.
    @Test func `the CPU list is not read yet while the core count is not known`() async {
        let world = await Self.world()
        await world.provider.set(facts: CPUFacts(
            physicalCores: .unknown(.notReported),
            logicalCores: .unknown(.notReported),
            levels: .unknown(.notReported),
            bootTime: .known(SystemTable.bootTime)
        ))
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.cpu)
        #expect(Self.cpu(world.feed)?.topUsers == .unknown(.notReported))
        await world.feed.show(.memory)
        #expect(Self.memory(world.feed)?.topUsers.isKnown == true)
    }

    /// Through the feed: while the CPU's facts are not read at all, the CPU list is not read yet, never ranked as if
    /// the Mac had one core; facts the source cannot give leave it unavailable; once they are read, it is known.
    @Test func `the CPU list is not read yet while the CPU's facts are not read`() async {
        let world = await Self.world()
        await world.provider.setFacts(of: CPUFacts.source, unknown: .notReported)
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.cpu)
        #expect(Self.cpu(world.feed)?.topUsers == .unknown(.notReported))
        await world.provider.setFacts(of: CPUFacts.source, unknown: .notCovered)
        await world.feed.refresh()
        #expect(Self.cpu(world.feed)?.topUsers == .unknown(.notCovered))
        await world.provider.set(facts: SystemTable.cores)
        await world.feed.refresh()
        #expect(Self.cpu(world.feed)?.topUsers.isKnown == true)
    }

    /// A gap that begins after "now", as one recorded while the model is built, is not in the model.
    @Test func `a gap that begins after now is not used`() async throws {
        let world = await Self.world()
        let gap = try #require(ObservationGap(
            from: Self.now.addingTimeInterval(0.5),
            to: Self.now.addingTimeInterval(2),
            reason: .sourceFailed
        ))
        await world.provider.record(gap, of: CPUFacts.source)
        await world.feed.open()
        await world.feed.show(.cpu)
        let model = try #require(Self.cpu(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.series.gaps.isEmpty })
        #expect(SystemDemoTests.reads(model.usage, 0.23, at: Self.now))
    }
}
