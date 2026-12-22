// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct PowerReadingsTests {
    static func readings(_ snapshot: PowerSourcesSnapshot) -> MetricReadings {
        let table = PowerCoverage.coverage(of: snapshot)
        let readings = PowerReadings.readings(from: snapshot, coverage: table)
        #expect(SourceCapabilities(coverage: table).contradictions(in: readings).isEmpty)
        return readings
    }

    static func reading(_ name: MetricName, in readings: MetricReadings) -> Observed<Double>? {
        readings[MetricID(name)]
    }

    static func ups(named name: String) -> MetricID {
        MetricID(PowerMetric.upsCharge, instance: .named(ObservedString(name)))
    }

    // MARK: - Supply and adapter

    @Test func `an adapter connected and charging`() {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.charging]))
        #expect(Self.reading(PowerMetric.supply, in: readings) == .known(Double(PowerSupply.external.rawValue)))
        #expect(Self.reading(PowerMetric.adapterRating, in: readings) == .known(65))
    }

    @Test func `an adapter connected and not charging`() {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.notCharging]))
        #expect(Self.reading(PowerMetric.supply, in: readings) == .known(Double(PowerSupply.external.rawValue)))
        #expect(Self.reading(PowerMetric.adapterRating, in: readings) == .known(65))
    }

    @Test func `no adapter on battery power`() {
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.onBattery], providing: "Battery Power", adapter: nil)
        let readings = Self.readings(snapshot)
        #expect(Self.reading(PowerMetric.supply, in: readings) == .known(Double(PowerSupply.battery.rawValue)))
        #expect(Self.reading(PowerMetric.adapterRating, in: readings) == .unknown(.notReported))
    }

    @Test func `drawing from a UPS is its own supply`() {
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.ups], providing: "UPS Power", adapter: nil)
        #expect(Self
            .reading(PowerMetric.supply, in: Self.readings(snapshot)) == .known(Double(PowerSupply.ups.rawValue)))
    }

    @Test func `an adapter that reports no rating has no rating reading`() {
        let snapshot = BatteryFixtures.snapshot(
            [BatteryFixtures.full],
            adapter: BatteryFixtures.adapter.without("Watts")
        )
        #expect(Self.reading(PowerMetric.adapterRating, in: Self.readings(snapshot)) == .unknown(.notReported))
    }

    @Test func `an unknown supply is not reported`() {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.full], providing: nil))
        #expect(Self.reading(PowerMetric.supply, in: readings) == .unknown(.notReported))
    }

    @Test(arguments: [false, true])
    func `low power mode is read as a state`(isOn: Bool) {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.full], lowPowerMode: isOn))
        let expected: LowPowerMode = isOn ? .enabled : .disabled
        #expect(Self.reading(PowerMetric.lowPowerMode, in: readings) == .known(Double(expected.rawValue)))
    }

    // MARK: - The power drawn

    /// The reading for a system load the registry entry gives.
    static func draw(systemLoad: Any) -> Observed<Double>? {
        let registry = BatteryFixtures.registry.with(["PowerTelemetryData": ["SystemLoad": systemLoad]])
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.onBattery], registry: registry)
        return reading(PowerMetric.draw, in: readings(snapshot))
    }

    @Test func `the power drawn is the system load in watts`() {
        #expect(Self.draw(systemLoad: 11300) == .known(11.3))
        #expect(Self.draw(systemLoad: 200) == .known(0.2))
        #expect(Self.draw(systemLoad: 999_949) == .known(999.949))
    }

    /// 140 is what the key would hold if it changed to watts, on a Mac drawing as much as the largest adapter gives.
    @Test(arguments: [199, 140, 1, 0, -11300, 999_950, 4_294_956_000, Int.max])
    func `a system load that cannot be right is not reported`(milliwatts: Int) {
        #expect(Self.draw(systemLoad: milliwatts) == .unknown(.notReported))
    }

    @Test func `a system load of the wrong type is not covered`() {
        #expect(Self.draw(systemLoad: "11300") == nil)
        #expect(Self.draw(systemLoad: 11300.5) == nil)
    }

    // MARK: - A Mac without a battery

    @Test func `a desktop reads its supply and Low Power Mode, and has no adapter rating`() {
        let readings = Self.readings(BatteryFixtures.snapshot([], adapter: nil, lowPowerMode: true))
        #expect(Self.reading(PowerMetric.supply, in: readings) == .known(Double(PowerSupply.external.rawValue)))
        #expect(Self.reading(PowerMetric.lowPowerMode, in: readings) == .known(Double(LowPowerMode.enabled.rawValue)))
        #expect(Self.reading(PowerMetric.adapterRating, in: readings) == nil)
    }

    @Test func `a desktop on a UPS reads the UPS's charge`() {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.ups], adapter: nil))
        #expect(readings[Self.ups(named: "Example UPS")] == .known(0.9))
    }

    // MARK: - UPS sources

    @Test func `only UPS sources are read, never another type`() {
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.full, BatteryFixtures.otherType, BatteryFixtures.ups])
        let charges = Self.readings(snapshot).filter { $0.key.name == PowerMetric.upsCharge }
        #expect(charges.keys.map(\.instance) == [.named(ObservedString("Example UPS"))])
    }

    @Test func `UPS sources that are absent, unnamed or named twice`() {
        let snapshot = BatteryFixtures.snapshot([
            BatteryFixtures.ups,
            BatteryFixtures.ups.with(["Current Capacity": 10]),
            BatteryFixtures.ups.with(["Name": "Gone", "Is Present": false]),
            BatteryFixtures.ups.without("Name"),
            BatteryFixtures.ups.with(["Name": "Second UPS", "Current Capacity": 101]),
        ])
        let charges = Self.readings(snapshot).filter { $0.key.name == PowerMetric.upsCharge }
        #expect(charges.count == 2)
        #expect(charges[Self.ups(named: "Example UPS")] == .known(0.9))
        #expect(charges[Self.ups(named: "Second UPS")] == .unknown(.notReported))
    }
}
