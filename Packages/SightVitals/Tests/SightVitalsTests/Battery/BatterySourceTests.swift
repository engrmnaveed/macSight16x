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

    @Test func `a battery missing for fewer reads in a row than the limit is a passing glitch`() async throws {
        let glitch = Array(
            repeating: BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])]),
            count: BatterySource.readsWithoutBatteryBeforeGone - 1
        )
        let present = BatteryFixtures.snapshot([BatteryFixtures.full])
        let source = Self.source(ScriptedPowerSources(snapshots: [present] + glitch + [present] + glitch + [present]))
        #expect(await source.capabilities().isAvailable)
        for _ in 1 ... 2 {
            for _ in glitch {
                await #expect(throws: SampleFailure.readFailed) {
                    try await source.sample(context: Self.context)
                }
            }
            // The battery is back, and the count starts again.
            #expect(try await source.sample(context: Self.context)[MetricID(BatteryMetric.charge)] == .known(1))
        }
    }

    @Test func `a battery missing for the limit of reads in a row is gone`() async {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        ))
        #expect(await source.capabilities().isAvailable)
        for _ in 1 ..< BatterySource.readsWithoutBatteryBeforeGone {
            await #expect(throws: SampleFailure.readFailed) {
                try await source.sample(context: Self.context)
            }
        }
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
        // Gone means gone: the next read says so at once.
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `the limit is long enough to outlast a glitch, at least a minute at the fastest rate`() {
        let fastest = PowerSourcesRead.rule.whileWatched * BatterySource.readsWithoutBatteryBeforeGone
        #expect(fastest >= .seconds(60))
    }

    // MARK: - Cancelled requests

    @Test func `a cancelled request reports the source available, and the next read decides there is no battery`(
    ) async {
        let source = Self.source(ScriptedPowerSources(nil, BatteryFixtures.snapshot([], adapter: nil)))
        let capabilities = await inCancelledTask { await source.capabilities() }
        #expect(capabilities == SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule))
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a cancelled request reports the source available, and the next read finds the battery`() async throws {
        let source = Self.source(ScriptedPowerSources(nil, BatteryFixtures.snapshot([BatteryFixtures.full])))
        let capabilities = await inCancelledTask { await source.capabilities() }
        let readings = try await source.sample(context: Self.context)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        #expect(readings[MetricID(BatteryMetric.charge)] == .known(1))
    }

    @Test func `a cancelled request after an answered one keeps the answered coverage`() async {
        let script = ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.everyKey]), nil)
        let source = Self.source(script)
        let answered = await source.capabilities()
        let cancelled = await inCancelledTask { await source.capabilities() }
        #expect(cancelled == answered)
        #expect(cancelled.coverage(of: BatteryMetric.voltage) == .exact)
    }

    @Test func `on a Mac without a battery, a cancelled request still reports none`() async {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([], adapter: nil), nil))
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
        #expect(await inCancelledTask { await source.capabilities() } == .unavailable(.hardwareAbsent))
    }

    @Test func `after the battery was taken to be gone, a cancelled request reports it gone`() async {
        let present = BatteryFixtures.snapshot([BatteryFixtures.full])
        let absent = BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        let gone = Array(repeating: absent, count: BatterySource.readsWithoutBatteryBeforeGone)
        let source = Self.source(ScriptedPowerSources(snapshots: [present] + gone + [nil]))
        #expect(await source.capabilities().isAvailable)
        for _ in gone {
            _ = try? await source.sample(context: Self.context)
        }
        #expect(await inCancelledTask { await source.capabilities() } == .unavailable(.hardwareAbsent))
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
