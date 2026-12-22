// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the battery dropdown shows (A7e; docs/engineering/views.md §6.7, §6.9): the charge over the hour, the state
/// with the time that belongs to it, a time never older than the charge beside it, the maximum capacity and the
/// condition only where the battery publishes them, and the top users by power.
extension DropdownFeedTests {
    /// The table with a battery that covers these metrics besides its charge.
    private static func table(battery metrics: MetricName...) -> [MetricSourceID: SourceCapabilities] {
        var table = table
        table[BatteryMetric.source] = SourceCapabilities(
            coverage: Dictionary(uniqueKeysWithValues: ([BatteryMetric.charge] + metrics).map { ($0, .exact) }),
            rule: SystemTable.battery.rule
        )
        return table
    }

    /// The battery dropdown after one sample of the battery `age` seconds before now.
    private static func shown(
        _ readings: [MetricName: Observed<Double>],
        table: [MetricSourceID: SourceCapabilities] = table,
        age: TimeInterval = 1
    ) async throws -> BatteryDropdown {
        let world = await world(table: table, minute: false)
        await world.provider.record(MetricSample(
            source: BatteryMetric.source,
            time: now.addingTimeInterval(-age),
            readings: Dictionary(uniqueKeysWithValues: readings.map { (MetricID($0.key), $0.value) })
        ))
        await world.feed.open()
        await world.feed.show(.battery)
        return try #require(battery(world.feed))
    }

    @Test func `the battery dropdown reads A7e's figures from the sampler`() async throws {
        let world = await Self.world(first: -300)
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.battery)
        let model = try #require(Self.battery(world.feed))
        #expect(SystemDemoTests.reads(model.charge, 0.78, at: Self.now))
        #expect(model.charge.series.points.count == 61)
        #expect(model.state == .onBattery)
        #expect(model.time == .known(18720))
        #expect(model.maximumCapacity == nil && model.condition == nil)
        guard case let .known(list) = model.topUsers else {
            Issue.record("The pass stands for now")
            return
        }
        #expect(list.measure == .power)
        #expect(list.rows.first.map { SystemDemoTests.name($0.name) } == "Xcode")
        #expect(list.notInList == nil)
    }

    // MARK: - The state and its time

    /// Each state shows the time that belongs to it, whatever else was read: the time to empty on battery, the time to
    /// full while charging, and none otherwise.
    @Test func `each state has its own time and no other`() async throws {
        let times: [BatteryDropdown.State: Observed<TimeInterval>] = [
            .onBattery: .known(600), .charging: .known(300),
        ]
        let states: [(Observed<Double>, BatteryDropdown.State)] = [
            (.known(0), .onBattery), (.known(1), .charging), (.known(2), .full), (.known(3), .notCharging),
            (.unknown(.notReported), .noReading), (.known(9), .noReading), (.known(0.5), .noReading),
        ]
        for (reading, state) in states {
            let model = try await Self.shown([
                BatteryMetric.charge: .known(0.5),
                BatteryMetric.state: reading,
                BatteryMetric.timeToEmpty: .known(600),
                BatteryMetric.timeToFull: .known(300),
            ])
            #expect(model.state == state)
            #expect(model.time == times[state], "\(state)")
        }
    }

    /// A time the system is still working out is not reported: the row says so, and no older estimate stands in.
    @Test func `a time still being estimated is not reported`() async throws {
        let model = try await Self.shown([
            BatteryMetric.charge: .known(0.5),
            BatteryMetric.state: .known(1),
            BatteryMetric.timeToFull: .unknown(.notReported),
        ])
        #expect(model.state == .charging && model.time == .unknown(.notReported))
    }

    /// The view shows a time with no age of its own, so one read before the charge or the state beside it is left out,
    /// though it would still stand for now alone.
    @Test(arguments: [BatteryMetric.charge, BatteryMetric.state])
    func `a time older than what it is shown beside is not reported`(newer: MetricName) async throws {
        let world = await Self.world(minute: false)
        let sample = { (seconds: Double, readings: [MetricID: Observed<Double>]) in
            MetricSample(source: BatteryMetric.source, time: Self.now.addingTimeInterval(seconds), readings: readings)
        }
        await world.provider.record(sample(-2, [
            MetricID(BatteryMetric.charge): .known(0.5),
            MetricID(BatteryMetric.state): .known(0),
            MetricID(BatteryMetric.timeToEmpty): .known(600),
        ]))
        await world.feed.open()
        await world.feed.show(.battery)
        var model = try #require(Self.battery(world.feed))
        #expect(model.time == .known(600))
        await world.provider.record(sample(-1, [MetricID(newer): .known(0)]))
        await world.feed.refresh()
        model = try #require(Self.battery(world.feed))
        #expect(model.state == .onBattery)
        #expect(model.time == .unknown(.notReported))
    }

    @Test func `a battery whose times are not covered never says one is coming`() async throws {
        let model = try await Self.shown(
            [BatteryMetric.charge: .known(0.5), BatteryMetric.state: .known(0)],
            table: Self.table(battery: BatteryMetric.state)
        )
        #expect(model.state == .onBattery && model.time == .unknown(.notCovered))
    }

    // MARK: - What only some batteries publish

    @Test func `the maximum capacity and the condition show only where the battery publishes them`() async throws {
        let table = Self.table(battery: BatteryMetric.state, BatteryMetric.maximumCapacity, BatteryMetric.health)
        let conditions: [(Observed<Double>, BatteryDropdown.Condition)] = [
            (.known(0), .good), (.known(1), .fair), (.known(2), .poor), (.known(3), .checkBattery),
            (.known(4), .permanentFailure), (.known(5), .noReading), (.unknown(.notReported), .noReading),
        ]
        for (health, condition) in conditions {
            let readings: [MetricName: Observed<Double>] = [
                BatteryMetric.charge: .known(0.5),
                BatteryMetric.state: .known(2),
                BatteryMetric.maximumCapacity: .known(0.91),
                BatteryMetric.health: health,
            ]
            let model = try await Self.shown(readings, table: table)
            #expect(SystemDemoTests.reads(model.maximumCapacity, 0.91, at: Self.now))
            #expect(model.condition == condition)
            // The same readings from a battery that does not cover them: no rows.
            let bare = try await Self.shown(readings)
            #expect(bare.maximumCapacity == nil && bare.condition == nil)
        }
    }

    // MARK: - States

    @Test func `before the battery is read, nothing reads as zero`() async throws {
        let world = await Self.world(
            table: Self.table(battery: BatteryMetric.state, BatteryMetric.maximumCapacity, BatteryMetric.health),
            minute: false
        )
        await world.feed.open()
        await world.feed.show(.battery)
        let model = try #require(Self.battery(world.feed))
        #expect(Self.metrics(model).count == 2)
        #expect(Self.metrics(model).allSatisfy { $0.state(at: Self.now) == .notReadYet })
        #expect(model.state == .notReadYet && model.time == nil)
        #expect(model.condition == .notReadYet)
        #expect(model.topUsers == .unknown(.notReported))
    }

    /// The battery is taken out, or the source loses it, while its dropdown shows.
    @Test func `a battery that goes while its dropdown shows is unavailable`() async throws {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.battery)
        await world.provider.set(.unavailable(.hardwareAbsent), of: BatteryMetric.source)
        await world.feed.refresh()
        let model = try #require(Self.battery(world.feed))
        #expect(world.feed.route == .dropdown(.battery))
        #expect(model.state == .unavailable(.notOnThisMac))
        #expect(model.charge.state(at: Self.now) == .unavailable(.notOnThisMac))
        #expect(model.time == nil && model.maximumCapacity == nil && model.condition == nil)
    }

    @Test func `nothing in the battery dropdown is dated after now`() async throws {
        let world = await Self.world()
        await world.provider.record(SystemSample.battery(at: Self.now.addingTimeInterval(0.5), SystemValues(
            charge: { _ in 0.1 }, batteryState: { _ in 1 }, timeLeft: { _ in 60 }
        )))
        await world.feed.open()
        await world.feed.show(.battery)
        let model = try #require(Self.battery(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.series.points.allSatisfy { $0.time <= Self.now } })
        #expect(SystemDemoTests.reads(model.charge, 0.78, at: Self.now))
        #expect(model.state == .onBattery && model.time == .known(18720))
    }
}
