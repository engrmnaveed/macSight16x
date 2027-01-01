// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

@Suite(.timeLimit(.minutes(10)))
struct DiscardedAnswerTests {
    /// Give a second update a turn between the real sample and its arrival at the sampler.
    private struct Interleaved: MetricSource {
        let id: MetricSourceID
        let table: SourceCapabilities
        let read: @Sendable () async throws -> MetricReadings

        func capabilities() -> SourceCapabilities {
            table
        }

        func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
            guard let value = try? await read() else { throw .readFailed }
            return value
        }
    }

    @Test(arguments: [false, true])
    func `an older sample cannot undo a network kinds reply`(refresh: Bool) async throws {
        typealias Net = NetworkSourceReadersTests
        let stand = StandInNetworkReaders(Net.interfaces)
        let source = NetworkSource(readers: stand.readers)
        _ = await source.capabilities()
        if refresh {
            stand.answer(Net.wifiOnly)
            await source.waitForKinds()
            _ = try await source.sample(context: Net.after(60))
        }
        let call = Interleaved(id: source.id, table: NetworkSource.available) {
            let sample = try await source.sample(context: Net.after(1))
            stand.answer(Net.wifiAndWired)
            await source.waitForKinds()
            return sample
        }
        var run = await SamplerRun.start([call])
        _ = await run.next(2)
        await run.stop()
        _ = try await source.sample(context: Net.after(1))
        let next = try await source.sample(context: Net.after(1))
        #expect(Net.totals(next).first == .known(1500))
    }

    @Test func `volume facts keep the newer holder of a shared UUID`() async throws {
        let uuid = DiskFixtures.startupUUID
        let first = DiskFixtures.volume("A", at: "/A", uuid: uuid)
        let second = DiskFixtures.volume("B", at: "/B", uuid: uuid)
        let script = Script([[first], [second], [second, first]].map { .success(VolumeSnapshot(volumes: $0)) })
        let source = DiskSpaceSource { space throws(SampleFailure) in try script.next(space) }
        let call = Interleaved(id: source.id, table: source.capabilities()) {
            let sample = try await source.sample(context: DiskFixtures.context(after: nil))
            _ = try await Task.detached { try await source.readFacts() }.value
            return sample
        }
        var run = await SamplerRun.start([call])
        _ = await run.next(2)
        await run.stop()
        let holders = try await source.volumes().map(\.instance)
        #expect(holders == [DiskFixtures.named(uuid), DiskFixtures.named("/A")])
    }

    @Test func `forgetting disk counters costs exactly one rate`() async throws {
        let script = Script([0, 800, 900, 950].map { DiskIOSourceTests.snapshot(read: $0) })
        let source = DiskIOSource { () throws(SampleFailure) in try script.next() }
        let context = DiskFixtures.context(after: 1)
        _ = try await source.sample(context: context)
        _ = try await source.sample(context: context)
        await source.discardAnswer()
        let first = try await source.sample(context: context)
        let second = try await source.sample(context: context)
        #expect(first[DiskIOSourceTests.rate] == .unknown(.notReported))
        #expect(second[DiskIOSourceTests.rate] == .known(50))
    }

    @Test func `component power starts with fresh counters after a discard`() async throws {
        typealias Power = ComponentPowerSourceTests
        let (source, _) = try await Power.begun(ScriptedReports(PowerFixtures.all))
        _ = try await source.sample(context: Power.after(5))
        await source.discardAnswer()
        #expect(await source.capabilities() == Power.every)
        #expect(try await source.sample(context: Power.after(5)) == Power.allUnknown)
        #expect(try await source.sample(context: Power.after(5)) == Power.readings)
    }

    @Test func `forgetting a battery answer leaves its shared power reading intact`() async throws {
        let gate = StuckRead()
        let calls = RunCount()
        let reads = PowerSourcesRead(read: {
            calls.add()
            if calls.value == 1 {
                gate.block()
            }
            return calls.value <= 2 ? PowerSourcesSharedReaderTests.snapshot : BatteryFixtures.snapshot([])
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        let battery = BatterySource(reads: reads)
        let power = PowerSource(reads: reads)
        let line = SourceRequestLine()
        await power.connect(SourceRequests(of: power.id, on: line))
        let held = Task { try await power.facts() }
        await gate.untilStarted()
        let first = Task { await battery.capabilities() }
        let second = Task { try await power.sample(context: BatterySourceTests.context) }
        while !Task.isCancelled, reads.reader.waitingCallers < 2 {
            await Task.yield()
        }
        gate.release()
        _ = try await held.value
        #expect(await first.value.isAvailable)
        _ = try await second.value
        #expect(calls.value == 2)
        await battery.discardAnswer()
        #expect(await battery.capabilities() == .unavailable(.hardwareAbsent))
        _ = try await power.sample(context: BatterySourceTests.context)
        #expect(line.take().factsChanged == [power.id])
    }
}
