// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct BatteryReadingsTests {
    /// One battery fixture and what it should read as.
    enum Case: CaseIterable, CustomTestStringConvertible {
        case onBattery, charging, full, notCharging, estimatingEmpty, estimatingFull

        var dictionary: [String: Any] {
            switch self {
            case .onBattery: BatteryFixtures.onBattery
            case .charging: BatteryFixtures.charging
            case .full: BatteryFixtures.full
            case .notCharging: BatteryFixtures.notCharging
            case .estimatingEmpty: BatteryFixtures.estimatingEmpty
            case .estimatingFull: BatteryFixtures.estimatingFull
            }
        }

        var state: BatteryState {
            switch self {
            case .onBattery, .estimatingEmpty: .onBattery
            case .charging, .estimatingFull: .charging
            case .full: .full
            case .notCharging: .notCharging
            }
        }

        var charge: Double {
            switch self {
            case .onBattery, .estimatingEmpty: 0.72
            case .charging, .estimatingFull: 0.41
            case .full: 1
            case .notCharging: 0.8
            }
        }

        var timeToEmpty: Observed<Double> {
            self == .onBattery ? .known(254 * 60) : .unknown(.notReported)
        }

        var timeToFull: Observed<Double> {
            self == .charging ? .known(83 * 60) : .unknown(.notReported)
        }

        var testDescription: String {
            "\(self)"
        }
    }

    static func readings(
        _ snapshot: PowerSourcesSnapshot,
        coverage: [MetricName: Coverage]? = nil
    ) -> MetricReadings {
        let table = coverage ?? snapshot.battery.map {
            BatteryCoverage.coverage(of: $0, registry: snapshot.batteryRegistry)
        } ?? [:]
        let readings = BatteryReadings.readings(from: snapshot, coverage: table)
        #expect(SourceCapabilities(coverage: table).contradictions(in: readings).isEmpty)
        return readings
    }

    static func readings(of battery: [String: Any], registry: [String: Any]? = nil) -> MetricReadings {
        readings(BatteryFixtures.snapshot([battery], registry: registry))
    }

    static func reading(_ name: MetricName, in readings: MetricReadings) -> Observed<Double>? {
        readings[MetricID(name)]
    }

    // MARK: - States

    @Test(arguments: Case.allCases)
    func `each state reads its charge, state and times`(fixture: Case) {
        let readings = Self.readings(of: fixture.dictionary)
        #expect(Self.reading(BatteryMetric.state, in: readings) == .known(Double(fixture.state.rawValue)))
        #expect(Self.reading(BatteryMetric.charge, in: readings) == .known(fixture.charge))
        #expect(Self.reading(BatteryMetric.timeToEmpty, in: readings) == fixture.timeToEmpty)
        #expect(Self.reading(BatteryMetric.timeToFull, in: readings) == fixture.timeToFull)
    }

    @Test func `still estimating is unknown, never zero`() {
        let empty = Self.readings(of: BatteryFixtures.estimatingEmpty)
        let full = Self.readings(of: BatteryFixtures.estimatingFull)
        #expect(Self.reading(BatteryMetric.timeToEmpty, in: empty) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.timeToFull, in: full) == .unknown(.notReported))
    }

    @Test func `a time that does not apply in this state is not reported, whatever the key says`() {
        // The real dictionary says zero for both times while full on the adapter; the header says neither is valid.
        let readings = Self.readings(of: BatteryFixtures.full)
        #expect(Self.reading(BatteryMetric.timeToEmpty, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.timeToFull, in: readings) == .unknown(.notReported))
    }

    @Test func `charging is reported over full, and an off-line battery has no state`() {
        let finishing = BatteryFixtures.charging.with(["Is Charged": true, "Current Capacity": 100])
        let offLine = BatteryFixtures.full.with(["Power Source State": "Off Line"])
        #expect(BatteryReadings.state(of: BatteryFixtures.battery(finishing)) == .known(.charging))
        #expect(BatteryReadings.state(of: BatteryFixtures.battery(offLine)) == .unknown(.notReported))
    }

    @Test func `only the battery's own metrics are read`() {
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.everyKey, BatteryFixtures.ups]))
        #expect(readings.keys.allSatisfy { $0.name.text.hasPrefix("battery.") && $0.instance == nil })
    }

    // MARK: - Missing and wrong keys

    @Test func `a missing capacity leaves the charge unknown and the rest as read`() {
        let readings = Self.readings(of: BatteryFixtures.onBattery.without("Current Capacity"))
        #expect(Self.reading(BatteryMetric.charge, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.state, in: readings) == .known(Double(BatteryState.onBattery.rawValue)))
    }

    @Test func `a missing power source state leaves the state and both times unknown`() {
        let readings = Self.readings(of: BatteryFixtures.onBattery.without("Power Source State"))
        #expect(Self.reading(BatteryMetric.state, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.timeToEmpty, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.timeToFull, in: readings) == .unknown(.notReported))
    }

    @Test func `on the adapter with neither charging key the state is unknown`() {
        let battery = BatteryFixtures.battery(BatteryFixtures.full.without("Is Charging", "Is Charged"))
        #expect(BatteryReadings.state(of: battery) == .unknown(.notReported))
    }

    @Test func `values of the wrong type are not read`() {
        let wrong = BatteryFixtures.onBattery.with(["Current Capacity": "72", "Time to Empty": 254.5])
        let readings = Self.readings(of: wrong)
        #expect(Self.reading(BatteryMetric.charge, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.timeToEmpty, in: readings) == .unknown(.notReported))
    }

    @Test(arguments: [(101, 100), (-1, 100), (50, 0)])
    func `a charge outside 0 to 1 is not reported`(current: Int, max: Int) {
        let readings = Self.readings(of: BatteryFixtures.full.with(["Current Capacity": current, "Max Capacity": max]))
        #expect(Self.reading(BatteryMetric.charge, in: readings) == .unknown(.notReported))
    }

    // MARK: - Keys only some batteries publish

    @Test func `voltage, current, health and maximum capacity where published`() {
        let readings = Self.readings(of: BatteryFixtures.everyKey)
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .known(12.65))
        #expect(Self.reading(BatteryMetric.current, in: readings) == .known(-1.52))
        #expect(Self.reading(BatteryMetric.health, in: readings) == .known(Double(BatteryHealth.fair.rawValue)))
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .known(0.96))
    }

    @Test func `none of them where not published`() {
        let readings = Self.readings(of: BatteryFixtures.full)
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == nil)
        #expect(Self.reading(BatteryMetric.health, in: readings) == nil)
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == nil)
        #expect(Self.reading(BatteryMetric.current, in: readings) == .known(0))
    }

    @Test(arguments: [0, -1])
    func `a voltage that is not above zero is not reported`(millivolts: Int) {
        let readings = Self.readings(of: BatteryFixtures.everyKey.with(["Voltage": millivolts]))
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .unknown(.notReported))
    }

    @Test func `a maximum capacity above the design capacity reads as the whole of it`() {
        let readings = Self.readings(of: BatteryFixtures.everyKey.with(["Nominal Capacity": 5100]))
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .known(1))
    }

    @Test func `a key published when asked and missing later is unknown, not left out`() {
        let coverage = BatteryCoverageTests.coverage(BatteryFixtures.everyKey)
        let later = BatteryFixtures.everyKey.without("Voltage", "BatteryHealth")
        let readings = Self.readings(BatteryFixtures.snapshot([later]), coverage: coverage)
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .unknown(.notReported))
        #expect(Self.reading(BatteryMetric.health, in: readings) == .unknown(.notReported))
    }

    @Test func `a key that appears after the coverage was reported is left out`() {
        let coverage = BatteryCoverageTests.coverage(BatteryFixtures.full)
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.everyKey]), coverage: coverage)
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == nil)
        #expect(Self.reading(BatteryMetric.health, in: readings) == nil)
    }

    // MARK: - The registry entry

    @Test func `cycles, voltage and maximum capacity from the registry entry`() {
        let readings = Self.readings(of: BatteryFixtures.full, registry: BatteryFixtures.registry)
        #expect(Self.reading(BatteryMetric.cycles, in: readings) == .known(37))
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .known(12.81))
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .known(0.92))
        // The entry's own current is not one of the allowed keys: the documented one is what is read.
        #expect(Self.reading(BatteryMetric.current, in: readings) == .known(0))
    }

    @Test func `the documented voltage and capacities are read where both places have them`() {
        let readings = Self.readings(of: BatteryFixtures.everyKey, registry: BatteryFixtures.registry)
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .known(12.65))
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .known(0.96))
    }

    @Test(arguments: [(0, Observed<Double>.known(0)), (-1, .unknown(.notReported))])
    func `a new battery has no cycles, and a count below none is not reported`(count: Int, expected: Observed<Double>) {
        let readings = Self.readings(of: BatteryFixtures.full, registry: BatteryFixtures.registry.with([
            "CycleCount": count,
        ]))
        #expect(Self.reading(BatteryMetric.cycles, in: readings) == expected)
    }

    @Test(arguments: [0, -12810])
    func `a registry voltage that is not above zero is not reported`(millivolts: Int) {
        let readings = Self.readings(of: BatteryFixtures.full, registry: BatteryFixtures.registry.with([
            "Voltage": millivolts,
        ]))
        #expect(Self.reading(BatteryMetric.voltage, in: readings) == .unknown(.notReported))
    }

    @Test(arguments: [(0, 5000), (-1, 5000), (4600, 0), (4600, -5000)])
    func `a capacity that is not above zero is not reported`(nominal: Int, design: Int) {
        let registry = BatteryFixtures.registry.with([
            "BatteryData": ["NominalChargeCapacity": nominal, "DesignCapacity": design],
        ])
        let readings = Self.readings(of: BatteryFixtures.full, registry: registry)
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .unknown(.notReported))
    }

    @Test func `a registry capacity above the design capacity reads as the whole of it`() {
        let registry = BatteryFixtures.registry.with([
            "BatteryData": ["NominalChargeCapacity": 5150, "DesignCapacity": 5000],
        ])
        let readings = Self.readings(of: BatteryFixtures.full, registry: registry)
        #expect(Self.reading(BatteryMetric.maximumCapacity, in: readings) == .known(1))
    }

    @Test func `a registry entry that is gone later leaves its metrics unknown and the rest as read`() {
        let coverage = BatteryCoverageTests.coverage(BatteryFixtures.charging, registry: BatteryFixtures.registry)
        let readings = Self.readings(BatteryFixtures.snapshot([BatteryFixtures.charging]), coverage: coverage)
        for metric in [BatteryMetric.cycles, BatteryMetric.voltage, BatteryMetric.maximumCapacity] {
            #expect(Self.reading(metric, in: readings) == .unknown(.notReported), "\(metric.text)")
        }
        #expect(Self.reading(BatteryMetric.charge, in: readings) == .known(0.41))
    }

    // MARK: - Finding the battery

    @Test func `a battery marked absent, one with no type, or a list without one, reads nothing`() {
        let absent = BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        let untyped = BatteryFixtures.snapshot([BatteryFixtures.full.without("Type")])
        let upsOnly = BatteryFixtures.snapshot([BatteryFixtures.ups], adapter: nil)
        let empty = BatteryFixtures.snapshot([], adapter: nil)
        for snapshot in [absent, untyped, upsOnly, empty] {
            #expect(snapshot.battery == nil)
            #expect(BatteryReadings.readings(from: snapshot, coverage: [BatteryMetric.charge: .exact]).isEmpty)
        }
    }

    @Test func `an entry with no type is never taken for anything`() {
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.full.without("Type"), BatteryFixtures.otherType])
        #expect(snapshot.battery == nil)
        #expect(snapshot.upsSources.isEmpty)
    }

    @Test func `the battery is found wherever it is in the list`() {
        let list = [BatteryFixtures.otherType, BatteryFixtures.ups, BatteryFixtures.charging]
        #expect(Self.reading(BatteryMetric.charge, in: Self.readings(BatteryFixtures.snapshot(list))) == .known(0.41))
    }
}
