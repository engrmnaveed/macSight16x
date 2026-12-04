// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct BatterySourceTests {
    static let context = SampleContext(
        time: Date(timeIntervalSince1970: 1_796_000_000),
        sincePrevious: nil,
        isContinuous: false
    )

    static func source(_ script: ScriptedPowerSources) -> BatterySource {
        BatterySource(reads: script.read)
    }

    @Test func `a Mac without a battery is unavailable, as hardware absent`() async {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([], adapter: nil)))
        #expect(source.id == BatteryMetric.source)
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a battery reads with the coverage it reported and the shared rule`() async throws {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.charging])))
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == PowerSourcesRead.rule)
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(BatteryMetric.charge)] == .known(0.41))
    }

    @Test func `readings never claim more than the reported coverage, even when a key appears later`() async throws {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.everyKey])
        ))
        let capabilities = await source.capabilities()
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(BatteryMetric.voltage)] == nil)
    }

    // MARK: - Failures

    @Test func `once a battery was reported, a read without one is a failed read, not a missing battery`() async {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])]),
            BatteryFixtures.snapshot([BatteryFixtures.full])
        ))
        #expect(await source.capabilities().isAvailable)
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
        // The next read finds the battery again.
        await #expect(throws: Never.self) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a first read that fails is tried again before the interface is called missing`() async {
        let script = ScriptedPowerSources(nil, nil, BatteryFixtures.snapshot([BatteryFixtures.full]))
        #expect(await Self.source(script).capabilities().isAvailable)
        #expect(script.reads == PowerSourcesRead.attempts)
    }

    @Test func `no power source information in every attempt is a missing interface, and a read fails`() async {
        let script = ScriptedPowerSources(nil)
        let source = Self.source(script)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(script.reads == PowerSourcesRead.attempts)
        await #expect(throws: SampleFailure.readFailed) {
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
            return
        }
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        for (metric, reading) in readings {
            guard case let .known(value) = reading else { continue }
            #expect(Self.isPlausible(value, for: metric.name), "\(metric.name.text)")
        }
    }

    /// Whether a value is in the range its metric's unit allows.
    static func isPlausible(_ value: Double, for name: MetricName) -> Bool {
        switch name {
        case BatteryMetric.charge, BatteryMetric.maximumCapacity:
            (0 ... 1).contains(value)
        case BatteryMetric.state:
            BatteryState(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.health:
            BatteryHealth(rawValue: Int(value)) != nil && value.rounded() == value
        case BatteryMetric.timeToEmpty, BatteryMetric.timeToFull:
            value >= 0
        case BatteryMetric.voltage:
            value > 0
        case BatteryMetric.current:
            value.isFinite
        default:
            false
        }
    }
}
