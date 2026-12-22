// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Testing

/// The battery's registry entry is read through undocumented keys, and only through the ones the project allows
/// (docs/decisions.md #42 A and #59). The first test is the rule: any other class, or any other key at either level,
/// fails it, whatever the entry holds.
struct BatteryRegistrySnapshotTests {
    /// A key may be asked for only because another is missing, or holds something odd. So the entry is read with every
    /// allowed key in every such state, in every combination, and every key asked for on any of those ways is noted.
    @Test func `whatever the entry holds, the class and the keys asked for are the allowed ones and no other`() throws {
        let registry = ScriptedRegistry(nil)
        let allowed = BatteryFixtures.registry
        let data = try #require(allowed["BatteryData"] as? [String: Any])
            .inEveryState(of: "NominalChargeCapacity", "DesignCapacity")
        let telemetry = try #require(allowed["PowerTelemetryData"] as? [String: Any]).inEveryState(of: "SystemLoad")
        var askedOfEntry: Set<String> = []
        var askedOfData: Set<String> = []
        var askedOfTelemetry: Set<String> = []
        var wasWalked = false
        for values in allowed.inEveryState(of: "CycleCount", "Voltage") {
            // Each dictionary inside the entry in every variant, then of the wrong type, then missing.
            for data in data.map(NotingDictionary.init(noting:)) + ["text", nil] as [Any?] {
                for telemetry in telemetry.map(NotingDictionary.init(noting:)) + ["text", nil] as [Any?] {
                    var values = values
                    values["BatteryData"] = data
                    values["PowerTelemetryData"] = telemetry
                    let entry = NotingDictionary(noting: values)
                    registry.set(entry)
                    // Read through the noting dictionaries, the entry gives what it gives without them.
                    #expect(BatteryRegistryReader.read(from: registry.find) == BatteryFixtures.registrySnapshot(values))
                    askedOfEntry.formUnion(entry.asked)
                    askedOfData.formUnion((data as? NotingDictionary)?.asked ?? [])
                    askedOfTelemetry.formUnion((telemetry as? NotingDictionary)?.asked ?? [])
                    wasWalked = wasWalked || [entry, data, telemetry].contains {
                        ($0 as? NotingDictionary)?.wasWalked == true
                    }
                }
            }
        }
        registry.set(nil)
        #expect(BatteryRegistryReader.read(from: registry.find) == nil)

        #expect(Set(registry.classes) == ["AppleSmartBattery"])
        #expect(askedOfEntry == ["BatteryData", "CycleCount", "PowerTelemetryData", "Voltage"])
        #expect(askedOfData == ["DesignCapacity", "NominalChargeCapacity"])
        #expect(askedOfTelemetry == ["SystemLoad"])
        #expect(!wasWalked)
    }

    @Test func `each figure is read from its own key`() {
        let snapshot = BatteryFixtures.registrySnapshot(BatteryFixtures.registry)
        #expect(snapshot.cycleCount == 37)
        #expect(snapshot.millivolts == 12810)
        #expect(snapshot.nominalCapacity == 4600)
        #expect(snapshot.designCapacity == 5000)
        #expect(snapshot.systemLoadMilliwatts == 11300)
    }

    @Test func `a registry with no such entry gives nothing`() {
        #expect(BatteryRegistryReader.read(from: ScriptedRegistry(nil).find) == nil)
    }

    @Test func `an entry with none of the keys gives nothing`() {
        let snapshot = BatteryFixtures.registrySnapshot(["Amperage": -900, "Serial": "MADE-UP-SERIAL"])
        #expect(snapshot.cycleCount == nil)
        #expect(snapshot.millivolts == nil)
        #expect(snapshot.nominalCapacity == nil)
        #expect(snapshot.designCapacity == nil)
        #expect(snapshot.systemLoadMilliwatts == nil)
    }

    @Test func `values of the wrong type are not read`() {
        let snapshot = BatteryFixtures.registrySnapshot([
            "CycleCount": "37",
            "Voltage": 12810.5,
            "BatteryData": [4600, 5000],
            "PowerTelemetryData": ["SystemLoad": true],
        ])
        #expect(snapshot == BatteryFixtures.registrySnapshot([:]))
    }

    // MARK: - When the entry is read

    @Test func `the entry is read only when the documented list has a battery`() {
        var reads = 0
        func read() -> BatteryRegistrySnapshot? {
            reads += 1
            return BatteryFixtures.registrySnapshot(BatteryFixtures.registry)
        }
        for sources in [[], [BatteryFixtures.ups], [BatteryFixtures.full.with(["Is Present": false])]] {
            #expect(BatteryFixtures.snapshot(sources).addingRegistry(from: read).batteryRegistry == nil)
        }
        #expect(reads == 0)
        #expect(BatteryFixtures.snapshot([BatteryFixtures.full]).addingRegistry(from: read).batteryRegistry != nil)
        #expect(reads == 1)
    }

    @Test func `adding the entry changes nothing the documented interface said`() {
        let documented = BatteryFixtures.snapshot([BatteryFixtures.everyKey, BatteryFixtures.ups], lowPowerMode: true)
        var added = documented.addingRegistry { BatteryFixtures.registrySnapshot(BatteryFixtures.registry) }
        #expect(added != documented)
        added.batteryRegistry = nil
        #expect(added == documented)
    }

    @Test func `an entry that answers only later is covered from the next answer on`() async throws {
        let source = BatterySource(reads: ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.full], registry: BatteryFixtures.registry)
        ).read)
        let context = BatterySourceTests.context
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: BatteryMetric.source, on: line))
        #expect(await source.capabilities().coverage(of: BatteryMetric.cycles) == .unavailable)
        #expect(try await source.sample(context: context)[MetricID(BatteryMetric.cycles)] == nil)
        #expect(line.take().capabilitiesChanged == [BatteryMetric.source])

        #expect(await source.capabilities().coverage(of: BatteryMetric.cycles) == .exact)
        #expect(try await source.sample(context: context)[MetricID(BatteryMetric.cycles)] == .known(37))
        #expect(line.take().capabilitiesChanged.isEmpty)
    }

    // MARK: - Which key a figure comes from

    @Test func `a documented key wins over the registry's`() {
        let figures = BatteryFigures(
            battery: BatteryFixtures.battery(BatteryFixtures.everyKey),
            registry: BatteryFixtures.registrySnapshot(BatteryFixtures.registry)
        )
        #expect(figures.millivolts == 12650)
        #expect(figures.capacities == BatteryFigures.Capacities(nominal: 4800, design: 5000))
        #expect(figures.cycleCount == 37)
    }

    @Test func `the registry fills in what the documented interface leaves out`() {
        let figures = BatteryFigures(
            battery: BatteryFixtures.battery(BatteryFixtures.full),
            registry: BatteryFixtures.registrySnapshot(BatteryFixtures.registry)
        )
        #expect(figures.millivolts == 12810)
        #expect(figures.capacities == BatteryFigures.Capacities(nominal: 4600, design: 5000))
    }

    @Test func `the two capacities always come from one place, never one from each`() {
        // The documented interface publishes a design capacity in another unit, and no nominal one.
        let battery = BatteryFixtures.battery(BatteryFixtures.full.with(["DesignCapacity": 100]))
        let both = BatteryFigures(
            battery: battery,
            registry: BatteryFixtures.registrySnapshot(BatteryFixtures.registry)
        )
        #expect(both.capacities == BatteryFigures.Capacities(nominal: 4600, design: 5000))
        let nominalOnly = BatteryFigures(
            battery: battery,
            registry: BatteryFixtures.registrySnapshot(["BatteryData": ["NominalChargeCapacity": 4600]])
        )
        #expect(nominalOnly.capacities == nil)
    }

    // MARK: - This Mac

    /// Reads this Mac's entry, if it has one. Asserts only what holds on any Mac, including the virtual Mac in CI,
    /// which has no battery, and prints nothing.
    @Test func `a live read finds an entry or none, and reads it the same way twice`() {
        let first = BatteryRegistryReader.read()
        let second = BatteryRegistryReader.read()
        // Compared first, so that a failure prints no figure of the Mac it runs on.
        let bothOrNeither = (first == nil) == (second == nil)
        let isSameBattery = first?.designCapacity == second?.designCapacity
        #expect(bothOrNeither && isSameBattery)
    }
}
