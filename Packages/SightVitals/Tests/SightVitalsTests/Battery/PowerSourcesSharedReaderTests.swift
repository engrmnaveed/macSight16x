// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The battery and power sources on one reader, as in the app, with a read the test holds: neither source can keep
/// the other waiting for good. Reads are held with a gate, never with a clock.
@Suite(.timeLimit(.minutes(10)))
struct PowerSourcesSharedReaderTests {
    static let context = BatterySourceTests.context
    static let snapshot = BatteryFixtures.snapshot([BatteryFixtures.charging])

    /// A battery and a power source that share one reader.
    struct Pair {
        let battery: BatterySource
        let power: PowerSource
        let reader: OffPoolReader
    }

    /// A battery and a power source that share one reader. The first read blocks until `stuck` is released.
    static func sources(_ stuck: StuckRead) -> Pair {
        let reads = PowerSourcesRead(read: {
            if stuck.begun == 0 {
                stuck.block()
            }
            return Self.snapshot
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        return Pair(battery: BatterySource(reads: reads), power: PowerSource(reads: reads), reader: reads.reader)
    }

    /// Starts a read of the power source that blocks, and returns once it is running.
    static func startStuck(_ power: PowerSource, _ stuck: StuckRead) async -> Task<MetricReadings, any Error> {
        let task = Task { try await power.sample(context: Self.context) }
        await stuck.untilStarted()
        return task
    }

    /// Starts a read of the battery source, and returns once it is waiting in line.
    static func startWaiting(
        _ battery: BatterySource,
        on reader: OffPoolReader
    ) async -> Task<MetricReadings, any Error> {
        let task = Task { try await battery.sample(context: Self.context) }
        while !Task.isCancelled, reader.waitingCallers == 0 {
            await Task.yield()
        }
        return task
    }

    @Test func `reads of the two sources that overlap take turns, and both succeed`() async throws {
        let stuck = StuckRead()
        let pair = Self.sources(stuck)
        let (battery, power, reader) = (pair.battery, pair.power, pair.reader)
        let first = await Self.startStuck(power, stuck)
        let second = await Self.startWaiting(battery, on: reader)

        stuck.release()
        #expect(try await first.value[MetricID(PowerMetric.supply)] == .known(Double(PowerSupply.external.rawValue)))
        #expect(try await second.value[MetricID(BatteryMetric.charge)] == .known(0.41))
    }

    @Test func `the two sources asked on the same wakeup are served by one call`() async throws {
        let stuck = StuckRead()
        let runs = RunCount()
        let reads = PowerSourcesRead(read: {
            runs.add()
            if runs.value == 1 {
                stuck.block()
            }
            return Self.snapshot
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        let battery = BatterySource(reads: reads)
        let power = PowerSource(reads: reads)

        // A read holds the reader while both sources are asked, as when both are due on one wakeup of the sampler.
        let held = Task { try await power.facts() }
        await stuck.untilStarted()
        let first = Task { try await battery.sample(context: Self.context) }
        while !Task.isCancelled, reads.reader.waitingCallers == 0 {
            await Task.yield()
        }
        let second = Task { try await power.sample(context: Self.context) }
        while !Task.isCancelled, reads.reader.waitingCallers == 1 {
            await Task.yield()
        }
        stuck.release()

        #expect(try await held.value.hasBattery)
        #expect(try await first.value[MetricID(BatteryMetric.charge)] == .known(0.41))
        #expect(try await second.value[MetricID(PowerMetric.supply)] == .known(Double(PowerSupply.external.rawValue)))
        // The held read, and one read for the two samples.
        #expect(runs.value == 2)
    }

    @Test func `a read of one source that never returns fails the other's reads, and holds none`() async throws {
        let stuck = StuckRead()
        let pair = Self.sources(stuck)
        let (battery, power, reader) = (pair.battery, pair.power, pair.reader)
        let held = await Self.startStuck(power, stuck)
        let waiting = await Self.startWaiting(battery, on: reader)

        // The read in line is let go when the one ahead of it becomes overdue; later reads fail at once. Each is one
        // failed read, a gap: the battery is not taken to be missing.
        reader.expireCurrentRead()
        await #expect(throws: SampleFailure.readFailed) { try await waiting.value }
        await #expect(throws: SampleFailure.readFailed) { try await battery.sample(context: Self.context) }
        await #expect(throws: SampleFailure.readFailed) { try await power.facts() }

        // The source whose own read is stuck returns when its read is cancelled, as when the sampler stops.
        held.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await held.value }

        stuck.release()
        await reader.drained()
        #expect(try await battery.sample(context: Self.context)[MetricID(BatteryMetric.charge)] == .known(0.41))
        #expect(try await power.facts().hasBattery)
        #expect(stuck.begun == 1)
    }

    @Test func `the power facts the sampler reads go through the shared reader, off the shared pool`() async throws {
        let stuck = StuckRead()
        let pair = Self.sources(stuck)
        let power: any MetricSource = pair.power
        let held = Task { try await pair.battery.sample(context: Self.context) }
        await stuck.untilStarted()

        // With the read ahead overdue, a facts read made beside the reader would read the power sources; through
        // it, it fails at once.
        pair.reader.expireCurrentRead()
        await #expect(throws: SampleFailure.readFailed) { try await power.readFacts() }
        stuck.release()
        #expect(try await held.value[MetricID(BatteryMetric.charge)] == .known(0.41))
        let facts = try #require(try await power.readFacts() as? PowerFacts)
        #expect(facts.hasBattery)
        #expect(stuck.begun == 1)
    }

    @Test func `with the reader held, a request for capabilities concludes nothing about the Mac`() async throws {
        let stuck = StuckRead()
        let pair = Self.sources(stuck)
        let (battery, power, reader) = (pair.battery, pair.power, pair.reader)
        let held = await Self.startStuck(power, stuck)
        _ = await Self.startWaiting(battery, on: reader)
        reader.expireCurrentRead()

        // Neither source has reported anything yet: each reports what every Mac or battery gives, never a missing
        // interface or a missing battery, and the next read decides.
        #expect(await battery.capabilities()
            == SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule))
        #expect(await power.capabilities()
            == SourceCapabilities(coverage: PowerCoverage.promised, rule: PowerSourcesRead.rule))

        stuck.release()
        _ = try await held.value
        // Asked again once the read has returned, each source reports what this Mac's snapshot shows.
        let found = await battery.capabilities()
        #expect(found.coverage(of: BatteryMetric.current) == .exact)
        #expect(await power.capabilities().coverage(of: PowerMetric.adapterRating) == .exact)
        let readings = try await battery.sample(context: Self.context)
        #expect(found.contradictions(in: readings).isEmpty)
    }

    @Test func `with the reader held, a request for capabilities repeats what the source last reported`() async throws {
        let stuck = StuckRead()
        let gone = BatteryFixtures.snapshot([], adapter: nil)
        // The first read answers; the second never returns.
        let runs = RunCount()
        let reads = PowerSourcesRead(read: {
            runs.add()
            if runs.value == 2 {
                stuck.block()
            }
            return gone
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        let battery = BatterySource(reads: reads)
        let power = PowerSource(reads: reads)
        #expect(await battery.capabilities() == .unavailable(.hardwareAbsent))

        let held = Task { try await power.sample(context: Self.context) }
        await stuck.untilStarted()
        let waiting = Task { await battery.capabilities() }
        while !Task.isCancelled, reads.reader.waitingCallers == 0 {
            await Task.yield()
        }
        reads.reader.expireCurrentRead()
        #expect(await waiting.value == .unavailable(.hardwareAbsent))
        #expect(await battery.capabilities() == .unavailable(.hardwareAbsent))

        stuck.release()
        _ = try await held.value
    }
}
