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

    @Test func `a key that appears later makes the source ask to be asked again, and is given once it has been`(
    ) async throws {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.everyKey])
        ))
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: BatteryMetric.source, on: line))
        let first = await source.capabilities()
        #expect(first.coverage(of: BatteryMetric.voltage) == .unavailable)
        #expect(line.take().capabilitiesChanged.isEmpty)

        // The read shows a voltage the reported coverage leaves out: it is not given yet, and the source says so.
        #expect(try await source.sample(context: Self.context)[MetricID(BatteryMetric.voltage)] == nil)
        #expect(line.take().capabilitiesChanged == [BatteryMetric.source])

        // Asked again, the source covers it, gives it, and has nothing more to say.
        let second = await source.capabilities()
        #expect(second.coverage(of: BatteryMetric.voltage) == .exact)
        let readings = try await source.sample(context: Self.context)
        #expect(readings[MetricID(BatteryMetric.voltage)] != nil)
        #expect(second.contradictions(in: readings).isEmpty)
        #expect(line.take().capabilitiesChanged.isEmpty)
    }

    @Test func `a key that goes missing later is unknown, and the source asks for nothing`() async throws {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.everyKey]),
            BatteryFixtures.snapshot([BatteryFixtures.full])
        ))
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: BatteryMetric.source, on: line))
        #expect(await source.capabilities().coverage(of: BatteryMetric.voltage) == .exact)
        let readings = try await source.sample(context: Self.context)
        #expect(readings[MetricID(BatteryMetric.voltage)] == .unknown(.notReported))
        #expect(line.take().capabilitiesChanged.isEmpty)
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

    @Test func `once a battery was seen, a request that shows none decides nothing: the reads count`() async {
        let source = Self.source(ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        ))
        let reported = await source.capabilities()
        #expect(reported.isAvailable)
        // Asked again in the middle of a glitch, as the sampler asks a failing source every minute.
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
        #expect(await source.capabilities() == reported)
        // The request neither adds to the count of reads without a battery nor starts it again.
        for _ in 2 ..< BatterySource.readsWithoutBatteryBeforeGone {
            await #expect(throws: SampleFailure.readFailed) {
                try await source.sample(context: Self.context)
            }
        }
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
        // Once the reads have called the battery gone, a request says so.
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
    }

    @Test func `once this run has had the battery, a request that finds no power sources keeps the last answer`(
    ) async {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.full]), nil))
        await source.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
        let reported = await source.capabilities()
        #expect(reported.isAvailable)
        // From now on no attempt finds any power source information: like one failed read, that proves nothing.
        #expect(await source.capabilities() == reported)
        // A new run has had no answer yet, so there the same request says the interface is missing.
        await source.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `a first request that could not look does not count, so the missing interface is still reported`(
    ) async {
        // No power source information at all, and the run's first request is cancelled before it can look, as one
        // refused behind a stuck read would be.
        let source = Self.source(ScriptedPowerSources(nil))
        await source.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
        let promised = SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule)
        #expect(await inCancelledTask { await source.capabilities() } == promised)
        // That table was not seen, so the next request that finds nothing says the interface is missing.
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `the limit is long enough to outlast a glitch, at least a minute at the fastest rate`() {
        let fastest = PowerSourcesRead.rule.whileWatched * BatterySource.readsWithoutBatteryBeforeGone
        #expect(fastest >= .seconds(60))
    }

    // MARK: - Cancelled requests

    @Test func `a cancelled request reports the source available, and the next read decides there is no battery`(
    ) async {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([], adapter: nil)))
        let capabilities = await inCancelledTask { await source.capabilities() }
        #expect(capabilities == SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule))
        await #expect(throws: SampleFailure.unavailable(.hardwareAbsent)) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a cancelled request reports the source available, and the next read finds the battery`() async throws {
        let source = Self.source(ScriptedPowerSources(BatteryFixtures.snapshot([BatteryFixtures.full])))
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
        case BatteryMetric.cycles:
            BatteryRanges.cycles.contains(Int(value)) && value.rounded() == value
        case BatteryMetric.voltage:
            BatteryRanges.voltage.contains(value)
        case BatteryMetric.current:
            value.isFinite
        default:
            false
        }
    }
}

extension BatterySourceTests {
    static let present = BatteryFixtures.snapshot([BatteryFixtures.full])
    static let absent = BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])

    /// A context for a read that began `since` after the last successful one, or with no time known.
    static func context(since: Duration?) -> SampleContext {
        SampleContext(time: context.time, sincePrevious: since, isContinuous: false)
    }

    /// Reads once, and says how the read ended: `nil` when it returned readings.
    static func failure(of source: BatterySource, since: Duration?) async -> SampleFailure? {
        do {
            _ = try await source.sample(context: context(since: since))
            return nil
        } catch {
            return error
        }
    }

    @Test func `twelve watched reads end at the twelfth, however late each comes`() async {
        let source = Self.source(ScriptedPowerSources(Self.present, Self.absent))
        #expect(await Self.failure(of: source, since: nil) == nil)
        // Every other wakeup 80 ms late, as wakeups can be: the reads are not quite five seconds apart.
        for read in 1 ... BatterySource.readsWithoutBatteryBeforeGone {
            let since = Duration.seconds(5 * read) + (read.isMultiple(of: 2) ? .zero : .milliseconds(80))
            let expected: SampleFailure = read == BatterySource.readsWithoutBatteryBeforeGone
                ? .unavailable(.hardwareAbsent) : .readFailed
            #expect(await Self.failure(of: source, since: since) == expected, "read \(read)")
        }
    }

    @Test func `reads a second apart end no sooner than the floor, and at the first read at or after it`() async {
        let source = Self.source(ScriptedPowerSources(Self.present, Self.absent))
        #expect(await Self.failure(of: source, since: nil) == nil)
        // The first read without a battery comes at one second; the floor ends 54 seconds later.
        let first = 1
        let last = first + Int(BatterySource.goneFloor.components.seconds)
        for second in first ..< last {
            #expect(await Self.failure(of: source, since: .seconds(second)) == .readFailed, "at \(second) s")
        }
        #expect(await Self.failure(of: source, since: .seconds(last)) == .unavailable(.hardwareAbsent))
    }

    @Test func `a read that shows the battery starts the count and the floor again`() async {
        let glitch = Array(repeating: Optional(Self.absent), count: 11)
        let source = Self.source(ScriptedPowerSources(snapshots: [Self.present] + glitch + [Self.present, Self.absent]))
        #expect(await Self.failure(of: source, since: nil) == nil)
        // Eleven reads without it, from one second on.
        for second in 1 ... 11 {
            #expect(await Self.failure(of: source, since: .seconds(second)) == .readFailed)
        }
        // The battery is back, and then gone again: the next read comes a minute after that successful read.
        #expect(await Self.failure(of: source, since: .seconds(12)) == nil)
        // Neither the eleven reads nor the time since the first of them count any more.
        let restart = 60
        let last = restart + Int(BatterySource.goneFloor.components.seconds)
        for second in restart ..< last {
            #expect(await Self.failure(of: source, since: .seconds(second)) == .readFailed, "at \(second) s")
        }
        #expect(await Self.failure(of: source, since: .seconds(last)) == .unavailable(.hardwareAbsent))
    }

    @Test func `with no time known, the count alone decides`() async {
        let source = Self.source(ScriptedPowerSources(Self.present, Self.absent))
        #expect(await Self.failure(of: source, since: nil) == nil)
        for read in 1 ... BatterySource.readsWithoutBatteryBeforeGone {
            let expected: SampleFailure = read == BatterySource.readsWithoutBatteryBeforeGone
                ? .unavailable(.hardwareAbsent) : .readFailed
            #expect(await Self.failure(of: source, since: nil) == expected, "read \(read)")
        }
    }

    @Test func `the floor is the watched intervals between the limit's reads, less a second`() {
        #expect(BatterySource.goneFloor == .seconds(54))
    }
}
