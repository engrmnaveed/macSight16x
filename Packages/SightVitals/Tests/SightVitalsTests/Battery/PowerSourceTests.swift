// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct PowerSourceTests {
    static let context = BatterySourceTests.context

    static func source(_ script: ScriptedPowerSources) -> PowerSource {
        PowerSource(reads: script.read)
    }

    @Test func `a Mac without a battery is available, with its supply and Low Power Mode`() async throws {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([], adapter: nil)))
        #expect(source.id == PowerMetric.source)
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == PowerSourcesRead.rule)
        #expect(capabilities.coverage(of: PowerMetric.adapterRating) == .unavailable)
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(PowerMetric.supply)] == .known(Double(PowerSupply.external.rawValue)))
        #expect(try await source.facts().hasBattery == false)
    }

    @Test func `a laptop reads its adapter and has facts about it`() async throws {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.charging])))
        let capabilities = await source.capabilities()
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(PowerMetric.adapterRating)] == .known(65))
        let facts = try await source.facts()
        #expect(facts.hasBattery)
        #expect(facts.adapter?.ratedPower == .known(65))
    }

    @Test func `a laptop whose registry entry publishes it reads the power it draws, until the entry is gone`(
    ) async throws {
        let whole = BatteryFixtures.snapshot([BatteryFixtures.onBattery], registry: BatteryFixtures.registry)
        let source = Self.source(ScriptedPowerSources(
            whole,
            whole,
            BatteryFixtures.snapshot([BatteryFixtures.onBattery])
        ))
        let capabilities = await source.capabilities()
        #expect(capabilities.coverage(of: PowerMetric.draw) == .exact)
        #expect(try await source.sample(context: Self.context)[MetricID(PowerMetric.draw)] == .known(11.3))
        let later = try await source.sample(context: Self.context)
        #expect(later[MetricID(PowerMetric.draw)] == .unknown(.notReported))
        #expect(capabilities.contradictions(in: later).isEmpty)
    }

    @Test func `readings never claim more than the reported coverage, even when an adapter appears later`(
    ) async throws {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([], adapter: nil),
            BatteryFixtures.snapshot([])
        ))
        let capabilities = await source.capabilities()
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(PowerMetric.adapterRating)] == nil)
    }

    @Test func `an adapter that appears later makes the source ask to be asked again`() async throws {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([], adapter: nil),
            BatteryFixtures.snapshot([])
        ))
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: PowerMetric.source, on: line))
        #expect(await source.capabilities().coverage(of: PowerMetric.adapterRating) == .unavailable)
        #expect(try await source.sample(context: Self.context)[MetricID(PowerMetric.adapterRating)] == nil)
        #expect(line.take().capabilitiesChanged == [PowerMetric.source])

        let second = await source.capabilities()
        #expect(second.coverage(of: PowerMetric.adapterRating) == .exact)
        #expect(try await source.sample(context: Self.context)[MetricID(PowerMetric.adapterRating)] == .known(65))
        #expect(line.take().capabilitiesChanged.isEmpty)
    }

    @Test func `a first read that fails is tried again before the interface is called missing`() async {
        let script = ScriptedPowerSources(nil, BatteryFixtures.snapshot([]))
        #expect(await Self.source(script).capabilities().isAvailable)
        #expect(script.reads == 2)
    }

    @Test func `a cancelled request reports the source available with what every Mac gives`() async throws {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.charging])))
        let capabilities = await inCancelledTask { await source.capabilities() }
        #expect(capabilities == SourceCapabilities(coverage: PowerCoverage.promised, rule: PowerSourcesRead.rule))
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(PowerMetric.supply)] == .known(Double(PowerSupply.external.rawValue)))
    }

    @Test func `with the interface missing, a cancelled request still reports it missing`() async {
        let source = Self.source(ScriptedPowerSources(nil))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(await inCancelledTask { await source.capabilities() } == .unavailable(.interfaceMissing))
    }

    @Test func `once this run has had the source, a request that finds no power sources keeps the last answer`(
    ) async {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.charging]), nil))
        await source.connect(SourceRequests(of: PowerMetric.source, on: SourceRequestLine()))
        let reported = await source.capabilities()
        #expect(reported.isAvailable)
        // From now on no attempt finds any power source information: like one failed read, that proves nothing.
        #expect(await source.capabilities() == reported)
        // A new run has had no answer yet, so there the same request says the interface is missing.
        await source.connect(SourceRequests(of: PowerMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `a first request that could not look does not count, so the missing interface is still reported`(
    ) async {
        // No power source information at all, and the run's first request is cancelled before it can look, as one
        // refused behind a stuck read would be.
        let source = Self.source(ScriptedPowerSources(nil))
        await source.connect(SourceRequests(of: PowerMetric.source, on: SourceRequestLine()))
        let promised = SourceCapabilities(coverage: PowerCoverage.promised, rule: PowerSourcesRead.rule)
        #expect(await inCancelledTask { await source.capabilities() } == promised)
        // That table was not seen, so the next request that finds nothing says the interface is missing.
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `no power source information in every attempt is a missing interface, and reads fail`() async {
        let source = Self.source(ScriptedPowerSources(nil))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
        await #expect(throws: SampleFailure.readFailed) {
            try await source.facts()
        }
    }

    // MARK: - This Mac

    /// Reads this Mac's power. Asserts only what holds on any Mac, including the virtual Mac in CI.
    @Test func `this Mac's power reads honestly, or the source says why it cannot`() async throws {
        let source = PowerSource()
        let capabilities = await source.capabilities()
        guard capabilities.isAvailable else {
            #expect(capabilities.unavailableReason == .interfaceMissing)
            return
        }
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        for (metric, reading) in readings {
            guard case let .known(value) = reading else { continue }
            #expect(Self.isPlausible(value, for: metric.name), "\(metric.name.text)")
        }
        let facts = try await source.facts()
        #expect(await facts.hasBattery == (BatterySource().capabilities().isAvailable))
    }

    /// Whether a value is in the range its metric's unit allows.
    static func isPlausible(_ value: Double, for name: MetricName) -> Bool {
        switch name {
        case PowerMetric.supply:
            PowerSupply(rawValue: Int(value)) != nil && value.rounded() == value
        case PowerMetric.lowPowerMode:
            LowPowerMode(rawValue: Int(value)) != nil && value.rounded() == value
        case PowerMetric.adapterRating:
            value > 0
        case PowerMetric.draw:
            value > 0 && SightFormatter.isPlausiblePower(value)
        case PowerMetric.upsCharge:
            (0 ... 1).contains(value)
        default:
            false
        }
    }
}
