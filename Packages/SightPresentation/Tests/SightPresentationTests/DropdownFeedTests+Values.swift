// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the dropdowns show (docs/engineering/views.md §6.7): A7a's and A7b's figures from the sampler and the
/// sources' facts, nothing read as zero, readings judged by the board's times, nothing dated after "now", the top users
/// from the latest pass, and the per-process sampler held while Glance is open.
extension DropdownFeedTests {
    /// Every metric a CPU dropdown holds.
    static func metrics(_ model: CPUDropdown) -> [VitalMetric] {
        [model.usage, model.user, model.system] + model.cores + model.loadAverages
    }

    /// Every metric a memory dropdown holds.
    static func metrics(_ model: MemoryDropdown) -> [VitalMetric] {
        [model.usedShare, model.used, model.app, model.wired, model.compressed, model.swapUsed, model.swapTotal]
    }

    // MARK: - Values

    @Test func `the CPU dropdown reads A7a's figures from the sampler and the CPU's facts`() async throws {
        let world = await Self.world(first: -300)
        await world.feed.open()
        await world.feed.show(.cpu)
        let model = try #require(Self.cpu(world.feed))
        let now = Self.now
        #expect(model.now == now)
        #expect(model.window == DateInterval(start: now.addingTimeInterval(-3600), end: now))
        #expect(SystemDemoTests.reads(model.usage, 0.23, at: now))
        #expect(SystemDemoTests.reads(model.user, 0.17, at: now))
        #expect(SystemDemoTests.reads(model.system, 0.06, at: now))
        #expect(zip(model.loadAverages, [2.41, 2.18, 1.96]).allSatisfy { SystemDemoTests.reads($0, $1, at: now) })
        #expect(model.cores.count == 12)
        #expect(zip(model.cores, SystemValues.coreShares).allSatisfy { core, share in
            share.map { SystemDemoTests.reads(core, $0, at: now) } ?? false
        })
        #expect(model.coreCount == .known(12))
        #expect(model.bootTime == .known(SystemTable.bootTime))
        // The value now comes from the recent readings: a minute and the slower interval and slack before it. The
        // chart's lines come from the hour.
        #expect(model.usage.series.points.first?.time == now.addingTimeInterval(-68))
        #expect(model.loadAverages.allSatisfy { $0.series.points.first?.time == now.addingTimeInterval(-68) })
        #expect(model.user.series.points.first?.time == now.addingTimeInterval(-300))
        #expect(model.system.series.points.count == 301)
    }

    @Test func `the memory dropdown reads A7b's figures from the sampler and the memory's facts`() async throws {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.memory)
        let model = try #require(Self.memory(world.feed))
        let now = Self.now
        #expect(SystemDemoTests.reads(model.usedShare, 0.61, at: now))
        #expect(SystemDemoTests.reads(model.used, 0.61 * 24 * Self.gibibyte, at: now))
        #expect(SystemDemoTests.reads(model.app, 9.8 * Self.gibibyte, at: now))
        #expect(SystemDemoTests.reads(model.wired, 3.1 * Self.gibibyte, at: now))
        #expect(SystemDemoTests.reads(model.compressed, 1.7 * Self.gibibyte, at: now))
        #expect(model.swapUsed.state(at: now) == .value(0))
        #expect(model.swapTotal.state(at: now) == .value(0))
        #expect(model.pressure == .normal)
        #expect(model.installed == .known(SystemTable.installed))
    }

    @Test func `before anything is read, nothing reads as zero`() async throws {
        let world = await Self.world(minute: false)
        await world.provider.setFacts(of: CPUFacts.source, unknown: .notReported)
        await world.provider.setFacts(of: MemoryFacts.source, unknown: .notReported)
        await world.feed.open()
        await world.feed.show(.cpu)
        let cpu = try #require(Self.cpu(world.feed))
        #expect(Self.metrics(cpu).allSatisfy { $0.state(at: Self.now) == .notReadYet })
        #expect(cpu.cores.isEmpty)
        #expect(cpu.coreCount == .unknown(.notReported))
        #expect(cpu.bootTime == .unknown(.notReported))
        #expect(cpu.topUsers == .unknown(.notReported))
        await world.feed.show(.memory)
        let memory = try #require(Self.memory(world.feed))
        #expect(Self.metrics(memory).allSatisfy { $0.state(at: Self.now) == .notReadYet })
        #expect(memory.pressure == .notReadYet)
        #expect(memory.installed == .unknown(.notReported))
    }

    /// A reading taken before its source was last set to be watched, as the board keeps the time, is judged at the
    /// slower interval until the first read after it, so a value does not flash "No reading" as the dropdown opens.
    @Test func `until the first read after watching, a reading is judged at the slower interval`() async throws {
        let world = await Self.world()
        await world.feed.open()
        world.clock.set(Self.now.addingTimeInterval(0.5))
        await world.feed.show(.cpu)
        await world.board.settle()
        #expect(world.board.watchedSince(CPUFacts.source) == Self.now.addingTimeInterval(0.5))
        // Four seconds after the last read, which came before the CPU was watched: judged at five, it stands.
        world.clock.set(Self.now.addingTimeInterval(4))
        await world.feed.refresh()
        var model = try #require(Self.cpu(world.feed))
        #expect(model.usage.series.readInterval == 5)
        #expect(model.user.series.readInterval == 5)
        #expect(SystemDemoTests.reads(model.usage, 0.23, at: model.now))
        // A read after the CPU was watched is judged at one second: three seconds later it no longer stands.
        await world.provider.record(SystemSample.cpu(at: Self.now.addingTimeInterval(4.5), SystemValues()))
        world.clock.set(Self.now.addingTimeInterval(7.6))
        await world.feed.refresh()
        model = try #require(Self.cpu(world.feed))
        #expect(model.usage.series.readInterval == 1)
        #expect(model.usage.state(at: model.now) == .noReading(nil))
    }

    /// A reading recorded while the model is built, as the next wakeup's, is dated after its "now": it is not used.
    @Test func `nothing is dated after now`() async throws {
        let world = await Self.world()
        await world.provider.record(SystemSample.cpu(at: Self.now.addingTimeInterval(0.5), SystemValues(
            usage: { _ in 0.9 }, user: { _ in 0.8 }, cores: { _ in Array(repeating: 0.9, count: 14) }
        )))
        await world.provider.record(Self.memory(at: Self.now.addingTimeInterval(0.5), 20))
        await world.feed.open()
        await world.feed.show(.cpu)
        let cpu = try #require(Self.cpu(world.feed))
        #expect(Self.metrics(cpu).allSatisfy { $0.series.points.allSatisfy { $0.time <= Self.now } })
        #expect(cpu.cores.count == 12)
        #expect(SystemDemoTests.reads(cpu.usage, 0.23, at: Self.now))
        await world.feed.show(.memory)
        let memory = try #require(Self.memory(world.feed))
        #expect(Self.metrics(memory).allSatisfy { $0.series.points.allSatisfy { $0.time <= Self.now } })
        #expect(SystemDemoTests.reads(memory.usedShare, 0.61, at: Self.now))
    }

    // MARK: - Top users

    @Test func `the top users come from the latest pass, and a pass too old or after now is not reported`() async {
        let world = await Self.world()
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now.addingTimeInterval(-6)))
        await world.feed.open()
        await world.feed.show(.cpu)
        guard case let .known(list)? = Self.cpu(world.feed)?.topUsers else {
            Issue.record("A pass six seconds old stands for now")
            return
        }
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == ["Xcode", "Claude Code", "Cursor", "Slack", "git"])
        world.clock.set(Self.now.addingTimeInterval(0.01))
        await world.feed.refresh()
        #expect(Self.cpu(world.feed)?.topUsers == .unknown(.notReported))
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now.addingTimeInterval(1)))
        await world.feed.refresh()
        #expect(Self.cpu(world.feed)?.topUsers == .unknown(.notReported))
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.refresh()
        #expect(Self.cpu(world.feed)?.topUsers.isKnown == true)
    }

    @Test func `with no per-process provider the top users cannot be read`() async {
        let world = await Self.world(processes: false)
        await world.feed.open()
        await world.feed.show(.memory)
        #expect(Self.memory(world.feed)?.topUsers == .unknown(.notCovered))
    }

    // MARK: - The per-process sampler

    @Test func `the per-process sampler is held while Glance is open, and let go when it closes`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.open()
        #expect(world.holds.asked == [true])
        await world.feed.show(.cpu)
        await world.feed.back()
        #expect(world.holds.asked == [true])
        world.feed.close()
        world.feed.close()
        #expect(world.holds.asked == [true, false])
    }
}
