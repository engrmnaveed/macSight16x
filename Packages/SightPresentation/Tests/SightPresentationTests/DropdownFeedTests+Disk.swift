// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the disk dropdown shows (A7d; docs/engineering/views.md §6.7, §6.8), from its two sources: the drives' rates
/// over the hour, every volume the facts hold with its space, and the top users by disk; each source judged by its own
/// interval, its own watch and its own gaps.
extension DropdownFeedTests {
    private static func volume(
        _ instance: MetricInstance,
        _ name: String,
        isStartup: Observed<Bool> = .known(false),
        isLocal: Bool = true
    ) -> DiskVolume {
        DiskVolume(
            instance: instance,
            name: .known(ObservedString(name)),
            isStartup: isStartup,
            isInternal: .known(true),
            isRemovable: .known(false),
            isLocal: isLocal
        )
    }

    @Test func `the disk dropdown reads A7d's figures from its two sources and the volumes' facts`() async throws {
        let world = await Self.world(first: -300)
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.disk)
        world.clock.set(Self.now.addingTimeInterval(0.5))
        await world.feed.refresh()
        let model = try #require(Self.disk(world.feed))
        #expect(SystemDemoTests.reads(model.read, 18_000_000, at: model.now))
        #expect(SystemDemoTests.reads(model.write, 6_000_000, at: model.now))
        #expect(model.read.series.points.count == 301 && model.write.series.points.count == 301)
        // Each with its own free space and size, by its instance and not by its place in the list.
        let volumes = Self.volumes(model)
        let startup = try #require(volumes.first { $0.isStartup == .known(true) })
        #expect(startup.name == .known(ObservedString("Startup")) && startup.isInternal == .known(true))
        #expect(SystemDemoTests.reads(startup.available, 412e9, at: model.now))
        #expect(startup.total == .known(994_000_000_000))
        let external = try #require(volumes.first { $0.isStartup == .known(false) })
        #expect(external.name == .known(ObservedString("External")) && external.isInternal == .known(false))
        #expect(SystemDemoTests.reads(external.available, 1.2e12, at: model.now))
        #expect(external.total == .known(2_000_000_000_000))
        #expect(volumes.count == 2)
        guard case let .known(list) = model.topUsers else {
            Issue.record("The pass stands for now")
            return
        }
        #expect(list.measure == .disk)
        #expect(list.rows.first.map { SystemDemoTests.name($0.name) } == "Safari")
    }

    /// The hour is read for the chart's two lines alone; a volume's space is read from its recent readings.
    @Test func `the disk chart's lines read the hour once, then only what is new`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.forgetPointReads()
        await world.feed.show(.disk)
        let hour = Self.now.addingTimeInterval(-3660)
        let first = await world.provider.pointReads.filter { $0.since == hour }
        #expect(first.map(\.metric.name) == [DiskIOMetrics.readRate, DiskIOMetrics.writeRate])
        await world.provider.record(Self.samples(from: 1, to: 1))
        world.clock.set(Self.now.addingTimeInterval(1.5))
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        let next = await world.provider.pointReads
        #expect(next.count == 6 && next.allSatisfy { $0.since > hour.addingTimeInterval(3000) })
    }

    // MARK: - Two sources

    /// The drives' activity stops being read while the volumes' space goes on, then the other way round: each keeps
    /// its own state and its own gap.
    @Test func `a gap in one of the disk's sources is not the other's`() async throws {
        let gap = try #require(ObservationGap(
            from: Self.now.addingTimeInterval(-0.5),
            to: Self.now.addingTimeInterval(-0.1),
            reason: .sourceFailed
        ))
        for source in [DiskIOMetrics.source, DiskSpaceMetrics.source] {
            let world = await Self.world(first: -61)
            await world.provider.record(gap, of: source)
            await world.feed.open()
            await world.feed.show(.disk)
            let model = try #require(Self.disk(world.feed))
            let space = Self.volumes(model).map(\.available)
            #expect([model.read, model.write].allSatisfy { $0.series.gaps.isEmpty == (source != DiskIOMetrics.source) })
            #expect(space.count == 2)
            #expect(space.allSatisfy { $0.series.gaps.isEmpty == (source != DiskSpaceMetrics.source) })
        }
    }

    /// The drives are read every second while watched and the volumes every ten: nine seconds after its last read the
    /// space still stands for now, and a rate that old does not.
    @Test func `each of the disk's sources is judged at its own interval`() async throws {
        let world = await Self.world(minute: false)
        await world.feed.open()
        await world.feed.show(.disk)
        await world.board.settle()
        // Read after both were set to be watched, so each is judged at its watched interval.
        await world.provider.record(Self.networkDiskAndBattery(at: 10))
        world.clock.set(Self.now.addingTimeInterval(19))
        await world.feed.refresh()
        let model = try #require(Self.disk(world.feed))
        #expect(model.read.series.readInterval == 1 && model.write.series.readInterval == 1)
        #expect(model.read.state(at: model.now) == .noReading(nil))
        let volumes = Self.volumes(model)
        #expect(volumes.allSatisfy { $0.available.series.readInterval == 10 })
        #expect(volumes.count { SystemDemoTests.reads($0.available, 412e9, at: model.now) } == 1)
        #expect(volumes.allSatisfy { $0.total.isKnown })
    }

    // MARK: - The volumes

    /// A network share is listed and its space is never read: it is unavailable, not "not read yet", which would never
    /// end, and it is never zero.
    @Test func `the space of a volume that is not local is unavailable`() async throws {
        let share = MetricInstance.named(ObservedString("share"))
        let world = await Self.world()
        await world.provider.set(facts: DiskSpaceFacts(volumes: [
            Self.volume(GlanceTable.startup, "Startup", isStartup: .known(true)),
            Self.volume(share, "Share", isLocal: false),
        ]))
        await world.feed.open()
        await world.provider.forgetPointReads()
        await world.feed.show(.disk)
        let volumes = try Self.volumes(#require(Self.disk(world.feed)))
        let model = try #require(volumes.first { $0.name == .known(ObservedString("Share")) })
        #expect(model.available.state(at: Self.now) == .unavailable(nil))
        #expect(model.total == .unknown(.notCovered))
        #expect(await world.provider.pointReads.allSatisfy { $0.metric.instance != share })
    }

    /// Which volume the Mac started from is the facts' own word, passed on as it is: none, two and not known.
    @Test(arguments: [
        [Observed.known(false), .known(false)],
        [.known(true), .known(true)],
        [.unknown(.notReported), .known(false)],
    ] as [[Observed<Bool>]])
    func `which volume is the startup one is the facts' word`(startup: [Observed<Bool>]) async throws {
        let world = await Self.world()
        await world.provider.set(facts: DiskSpaceFacts(volumes: [
            Self.volume(.index(0), "First", isStartup: startup[0]),
            Self.volume(.index(1), "Second", isStartup: startup[1]),
        ]))
        await world.feed.open()
        await world.feed.show(.disk)
        let volumes = try Self.volumes(#require(Self.disk(world.feed)))
        #expect(volumes.map(\.isStartup) == startup)
        #expect(volumes.map(\.instance) == [ObservedString("0"), ObservedString("1")])
    }

    /// A size that cannot be a size is not reported: never a size of zero, and never a trap.
    @Test(arguments: [-1, .nan, .infinity, 1e30] as [Double])
    func `a volume's size that cannot be right is not reported`(total: Double) async throws {
        let world = await Self.world(minute: false)
        await world.provider.record(GlanceTable.diskSample(at: Self.now, available: 412e9, total: total))
        await world.feed.open()
        await world.feed.show(.disk)
        let volumes = try Self.volumes(#require(Self.disk(world.feed)))
        let startup = try #require(volumes.first { $0.isStartup == .known(true) })
        #expect(startup.total == .unknown(.notReported))
        #expect(SystemDemoTests.reads(startup.available, 412e9, at: Self.now))
    }

    // MARK: - States

    @Test func `before the disk is read, nothing reads as zero and the volumes keep why`() async throws {
        let world = await Self.world(minute: false)
        await world.feed.open()
        await world.feed.show(.disk)
        var model = try #require(Self.disk(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.state(at: Self.now) == .notReadYet })
        #expect(Self.volumes(model).map(\.total) == [.unknown(.notReported), .unknown(.notReported)])
        #expect(model.topUsers == .unknown(.notReported))
        for reason in [UnknownReason.notReported, .notCovered] {
            await world.provider.setFacts(of: DiskSpaceMetrics.source, unknown: reason)
            await world.feed.refresh()
            model = try #require(Self.disk(world.feed))
            #expect(model.volumes == .unknown(reason))
        }
    }

    @Test func `nothing in the disk dropdown is dated after now`() async throws {
        let world = await Self.world()
        let later = Self.now.addingTimeInterval(0.5)
        let values = SystemValues(read: { _ in 9e9 }, write: { _ in 9e9 })
        await world.provider.record(SystemSample.wakeup(at: later, values))
        await world.provider.record(GlanceTable.diskSample(at: later, available: 1, total: 2))
        await world.feed.open()
        await world.feed.show(.disk)
        let model = try #require(Self.disk(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.series.points.allSatisfy { $0.time <= Self.now } })
        #expect(SystemDemoTests.reads(model.read, 18_000_000, at: Self.now))
        #expect(Self.volumes(model).contains { $0.total == .known(994_000_000_000) })
    }
}
