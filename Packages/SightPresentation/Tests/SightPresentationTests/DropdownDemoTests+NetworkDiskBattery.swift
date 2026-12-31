// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The network, disk and battery dropdowns in demo mode at 10:02: A7c's, A7d's and A7e's figures. The sample laptop's
/// strip has no disk tile, so there the disk dropdown is shown by asking the feed for it; on the sample Mac without a
/// battery its tile opens it (`DemoMacScreensTests`), with the same figures.
extension DropdownDemoTests {
    /// Whether a line draws the sample hour, from the window's start to now or the last read before it.
    private static func drawsTheHour(_ line: VitalMetric, _ window: DateInterval) -> Bool {
        guard let first = line.series.points.first, let last = line.series.points.last else { return false }
        return first.time <= window.start.addingTimeInterval(5) && last.time > window.end.addingTimeInterval(-5)
    }

    private static func size(_ volume: DiskDropdown.Volume) -> Double? {
        guard case let .known(bytes) = volume.total else { return nil }
        return Double(bytes)
    }

    private static func users(_ list: Observed<ProcessList>) -> ProcessList? {
        guard case let .known(list) = list else { return nil }
        return list
    }

    @Test func `the network dropdown at 10:02 reads A7c's figures`() async throws {
        let shown = await Self.shown(.network)
        let model = try #require(DropdownFeedTests.network(shown.glance))
        let now = VitalsWiringTests.now
        #expect(model.now == now)
        #expect(SystemDemoTests.reads(model.received, 4_200_000, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.sent, 310_000, at: now, digits: 2))
        #expect(!model.isOffline)
        #expect([model.received, model.sent].allSatisfy { Self.drawsTheHour($0, model.window) })
        // One port that counts and is up, whose IPv4 address the row shows.
        guard case let .known(ports) = model.ports else {
            Issue.record("The sample Mac's interfaces are known")
            return
        }
        let counted = ports.filter { $0.isCounted == .known(true) && $0.isUp }
        #expect(counted.map(\.ipv4Addresses) == [[ObservedString("192.168.1.24")]])
        await Self.end(shown)
    }

    @Test(arguments: DemoMac.allCases)
    func `the disk dropdown at 10:02 reads A7d's figures`(mac: DemoMac) async throws {
        let shown = await Self.shown(.disk, on: mac)
        let model = try #require(DropdownFeedTests.disk(shown.glance))
        let now = VitalsWiringTests.now
        #expect(SystemDemoTests.reads(model.read, 18_000_000, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.write, 6_000_000, at: now, digits: 2))
        #expect([model.read, model.write].allSatisfy { Self.drawsTheHour($0, model.window) })
        let volumes = DropdownFeedTests.volumes(model)
        #expect(volumes.count == 2)
        let startup = try #require(volumes.first { $0.isStartup == .known(true) })
        #expect(SystemDemoTests.name(startup.name) == "Macintosh HD" && startup.isInternal == .known(true))
        #expect(SystemDemoTests.reads(startup.available, 412e9, at: now))
        #expect(Self.size(startup).map { SystemDemoTests.reads($0, 994e9) } == true)
        let backup = try #require(volumes.first { $0.isStartup == .known(false) })
        #expect(SystemDemoTests.name(backup.name) == "Backup" && backup.isInternal == .known(false))
        #expect(SystemDemoTests.reads(backup.available, 1.2e12, at: now, digits: 2))
        #expect(Self.size(backup).map { SystemDemoTests.reads($0, 2e12, digits: 2) } == true)
        let list = try #require(Self.users(model.topUsers))
        #expect(list.measure == .disk && list.notInList == nil && list.notReadable == 214)
        let names = ["Xcode", "Claude Code", "Safari", "Cursor", "macOS"]
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == names)
        let services = try #require(list.rows.first { $0.id == .macOS })
        #expect(services.members.map(\.id.pid) == [105, 101, 102, 103])
        #expect(services.moreMembers == 208)
        await Self.end(shown)
    }

    /// The sample battery has a maximum capacity, the frame's "Health 91%", and publishes no condition, so the dropdown
    /// has two rows: the time's and the capacity's.
    @Test func `the battery dropdown at 10:02 reads A7e's figures`() async throws {
        let shown = await Self.shown(.battery)
        let model = try #require(DropdownFeedTests.battery(shown.glance))
        let now = VitalsWiringTests.now
        #expect(SystemDemoTests.reads(model.charge, 0.78, at: now, digits: 2))
        #expect(Self.drawsTheHour(model.charge, model.window))
        #expect(model.state == .onBattery)
        #expect(model.time == .known(5 * 3600 + 12 * 60))
        let capacity = try #require(model.maximumCapacity)
        #expect(SystemDemoTests.reads(capacity, 0.91, at: now, digits: 2))
        #expect(model.condition == nil)
        let list = try #require(Self.users(model.topUsers))
        #expect(list.measure == .power && list.notInList == nil && list.notReadable == 214)
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == ["Claude Code", "Xcode", "Cursor", "macOS", "Slack"])
        let services = try #require(list.rows.first { $0.id == .macOS })
        #expect(services.members.map(\.id.pid) == [101, 102, 103, 104])
        #expect(services.moreMembers == 208)
        await Self.end(shown)
    }
}
