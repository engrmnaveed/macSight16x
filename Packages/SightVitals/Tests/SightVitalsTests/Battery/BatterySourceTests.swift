// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

struct BatterySourceTests {
    static let context = SampleContext(
        time: Date(timeIntervalSince1970: 1_796_000_000),
        sincePrevious: nil,
        isContinuous: false
    )

    /// A source that reads the given snapshots in turn, then the last one again.
    static func source(_ snapshots: PowerSourcesSnapshot?...) -> BatterySource {
        let script = Script(snapshots)
        return BatterySource { script.next() }
    }

    /// Snapshots handed out in order, the last one for good.
    final class Script: Sendable {
        private let remaining: Mutex<[PowerSourcesSnapshot?]>

        init(_ snapshots: [PowerSourcesSnapshot?]) {
            remaining = Mutex(snapshots)
        }

        func next() -> PowerSourcesSnapshot? {
            remaining.withLock { $0.count > 1 ? $0.removeFirst() : $0.first.flatMap(\.self) }
        }
    }

    @Test func `a Mac without a battery is unavailable, as hardware absent`() async throws {
        let source = Self.source(BatteryFixtures.snapshot([], adapter: nil))
        #expect(source.id == BatteryMetric.source)
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
        #expect(try await source.facts().hasBattery == false)
    }

    @Test func `no power source information at all is a missing interface, and a failed read`() async {
        let source = Self.source(nil)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
        await #expect(throws: SampleFailure.readFailed) {
            try await source.facts()
        }
    }

    @Test func `a battery reads with the coverage it reported and the slower rule`() async throws {
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.charging, BatteryFixtures.accessory])
        let source = Self.source(snapshot)
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == BatteryCoverage.rule)
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(BatteryMetric.charge)] == .known(0.41))
        #expect(readings.keys.contains { $0.name == BatteryMetric.accessoryCharge })
    }

    @Test func `readings never claim more than the reported coverage, even when a key appears later`() async throws {
        let source = Self.source(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.everyKey])
        )
        let capabilities = await source.capabilities()
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(BatteryMetric.voltage)] == nil)
    }

    @Test func `a battery that goes away while being read makes the source unavailable`() async {
        let source = Self.source(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        )
        _ = await source.capabilities()
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
    }

    // MARK: - This Mac

    /// Reads this Mac's battery, or finds none. Asserts only what holds on any Mac, including the virtual Mac in CI,
    /// which has no battery.
    @Test func `this Mac's battery reads honestly, or the source says why it cannot`() async throws {
        let source = BatterySource()
        let capabilities = await source.capabilities()
        guard capabilities.isAvailable else {
            await #expect(throws: SampleFailure.self) {
                try await source.sample(context: Self.context)
            }
            if capabilities.unavailableReason == .hardwareAbsent {
                #expect(try await source.facts().hasBattery == false)
            }
            return
        }
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(try await source.facts().hasBattery)
        for (metric, reading) in readings {
            guard case let .known(value) = reading else { continue }
            #expect(Self.isPlausible(value, for: metric.name), "\(metric.name.text)")
        }
    }

    /// Whether a value is in the range its metric's unit allows.
    static func isPlausible(_ value: Double, for name: MetricName) -> Bool {
        switch name {
        case BatteryMetric.charge, BatteryMetric.maximumCapacity, BatteryMetric.accessoryCharge:
            (0 ... 1).contains(value)
        case BatteryMetric.state:
            BatteryState(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.health:
            BatteryHealth(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.supply:
            PowerSupply(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.lowPowerMode:
            LowPowerMode(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.timeToEmpty, BatteryMetric.timeToFull, BatteryMetric.voltage:
            value >= 0
        case BatteryMetric.adapterPower:
            value > 0
        case BatteryMetric.current:
            value.isFinite
        default:
            false
        }
    }
}
