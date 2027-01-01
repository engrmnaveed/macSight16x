// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// The battery and power sources in a sampler, on the test's clock: what the sampler's second pass (M1-20) gives a
/// source that reported its coverage once. Power source snapshots are the fixtures'; nothing reads this Mac.
@Suite(.timeLimit(.minutes(10)))
struct BatterySamplerTests {
    static let battery = BatteryMetric.source
    static let voltage = MetricID(BatteryMetric.voltage)

    static func capabilities(_ fixture: [String: Any]) -> SourceCapabilities {
        SourceCapabilities(
            coverage: BatteryCoverageTests.coverage(fixture),
            rule: PowerSourcesRead.rule
        )
    }

    /// What every Mac gives, which a source reports when its first request could not look.
    static func promised(_ id: MetricSourceID) -> SourceCapabilities {
        SourceCapabilities(
            coverage: id == battery ? BatteryCoverage.promised : PowerCoverage.promised,
            rule: PowerSourcesRead.rule
        )
    }

    /// A metric the fixture's snapshot gives that `promised` leaves out.
    static func beyondPromised(_ id: MetricSourceID) -> MetricID {
        MetricID(id == battery ? BatteryMetric.current : PowerMetric.adapterRating)
    }

    /// What a source reports when its request can look at `snapshot`.
    static func answer(of id: MetricSourceID, to snapshot: PowerSourcesSnapshot) async -> SourceCapabilities {
        let reads = PowerSourcesRead(read: { snapshot }, pause: .zero)
        return id == battery ? await BatterySource(reads: reads).capabilities() : await PowerSource(reads: reads)
            .capabilities()
    }

    static func samples(_ updates: [VitalsUpdate]) -> [MetricSample] {
        updates.compactMap { update in
            guard case let .sampled(sample) = update else { return nil }
            return sample
        }
    }

    @Test func `a request refused behind a slow first read is put right by the next read, without a restart`(
    ) async {
        // The two sources share one reader, as in the app. The first read of the power sources is slow but works:
        // it holds the reader until the test lets it go.
        let stuck = StuckRead()
        let snapshot = BatteryFixtures.snapshot([BatteryFixtures.charging])
        let reads = PowerSourcesRead(read: {
            if stuck.begun == 0 {
                stuck.block()
            }
            return snapshot
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        var run = await SamplerRun.start(
            [BatterySource(reads: reads), PowerSource(reads: reads)],
            watched: [Self.battery, PowerMetric.source]
        )

        // Both sources are asked at once. Whichever asked first holds the reader with the slow read. The other's
        // request waits behind it, and is refused once the read ahead is overdue, as after the reader's second of
        // patience. It learns nothing, so it reports what every Mac gives, and its first read fails.
        await stuck.untilStarted()
        while !Task.isCancelled, reads.reader.waitingCallers == 0 {
            await Task.yield()
        }
        reads.reader.expireCurrentRead()
        let refusal = await run.next(1)
        guard case let .capabilitiesChanged(refused, _)? = refusal.first else {
            Issue.record("No source reported its capabilities once its request was refused")
            stuck.release()
            await run.stop()
            return
        }
        let held: MetricSourceID = refused == Self.battery ? PowerMetric.source : Self.battery
        #expect(refusal == [.capabilitiesChanged(refused, Self.promised(refused))])
        await run.untilFailed(refused, at: 0)

        // The slow read returns, and the source that made it reports all that the snapshot shows.
        stuck.release()
        let answered = await run.next(2)
        #expect(await answered.first == .capabilitiesChanged(held, Self.answer(of: held, to: snapshot)))
        #expect(Self.samples(answered).map(\.source) == [held])

        // Nothing asks the refused source again before the minute, so it keeps what every Mac gives until its next
        // read. That read shows more: the source says its coverage changed, the sampler asks again, and the full
        // table is published.
        #expect(await run.sampler.capabilities(of: refused) == Self.promised(refused))
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        let full = await Self.answer(of: refused, to: snapshot)
        let atFive = await run.next(4)
        #expect(atFive.contains(.missed(refused, VitalsSamplerTests.gap(run.clock, 0, 5, .sourceFailed))))
        #expect(atFive.contains(.capabilitiesChanged(refused, full)))
        let first = Self.samples(atFive).first { $0.source == refused }
        #expect(first != nil && first?.readings[Self.beyondPromised(refused)] == nil)

        // From the next read on, its readings are those of the full table. The sampler looks once more for notes at
        // the second after the source's, finds none, and sleeps until the read.
        await run.clock.waitForSleepers(until: [6])
        run.clock.advance(to: 6)
        await run.clock.waitForSleepers(until: [10])
        run.clock.advance(to: 10)
        let next = await Self.samples(run.next(2)).first { $0.source == refused }
        #expect(next?.readings[Self.beyondPromised(refused)] != nil)
        #expect(next.map { full.contradictions(in: $0.readings).isEmpty } == true)
        await run.stop()
    }

    @Test func `a key the battery publishes later is covered and read without a restart`() async {
        let script = ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.everyKey])
        )
        var run = await SamplerRun.start([BatterySource(reads: script.read)], watched: [Self.battery])
        #expect(await run.next(1) == [.capabilitiesChanged(Self.battery, Self.capabilities(BatteryFixtures.full))])

        // The first read shows a voltage the reported coverage leaves out. The reading is held back, and the source
        // says its coverage changed.
        let first = await Self.samples(run.next(1))
        #expect(first.map(\.time) == [run.clock.date(0)])
        #expect(first.first?.readings[Self.voltage] == nil)
        #expect(first.first?.readings[MetricID(BatteryMetric.charge)] == .known(0.72))

        // The sampler asks again at the next second, since a source is asked at most once a second, and publishes
        // the wider table.
        let covered = Self.capabilities(BatteryFixtures.everyKey)
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1)
        #expect(await run.next(1) == [.capabilitiesChanged(Self.battery, covered)])

        // From the next read on the voltage is published, under a table that covers it.
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        guard case let .sampled(second)? = await run.next(1).first else {
            Issue.record("The read at 5 s was not published")
            return
        }
        #expect(second.readings[Self.voltage] == .known(12.65))
        #expect(covered.contradictions(in: second.readings).isEmpty)
        await run.stop()
    }

    @Test func `a battery taken to be gone is asked about every minute, and read again when it is back`() async {
        let present = BatteryFixtures.snapshot([BatteryFixtures.full])
        let gone = BatteryFixtures.snapshot([BatteryFixtures.full.with(["Is Present": false])])
        // What the power sources show is the test's to switch, so no count of reads decides it.
        let isPresent = Mutex(true)
        let reads = PowerSourcesRead(read: { isPresent.withLock { $0 } ? present : gone }, pause: .zero)
        var run = await SamplerRun.start([BatterySource(reads: reads)], watched: [Self.battery])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [5])

        // Twelve reads in a row without the battery, a minute at the watched rate, and it is taken to be gone. The
        // sampler's question at the minute, in the middle of that, decides nothing.
        isPresent.withLock { $0 = false }
        for slot in stride(from: 5.0, through: 55.0, by: 5.0) {
            run.clock.advance(to: slot)
            await run.untilFailed(Self.battery, at: slot)
            if slot > 5 {
                let gap = VitalsSamplerTests.gap(run.clock, slot - 5, slot, .sourceFailed)
                #expect(await run.next(1) == [.missed(Self.battery, gap)])
            }
            await run.clock.waitForSleepers(until: [slot + 5])
        }
        #expect(await run.sampler.capabilities(of: Self.battery)?.isAvailable == true)
        run.clock.advance(to: 60)
        let lost = await run.next(2)
        #expect(lost.contains(.missed(Self.battery, VitalsSamplerTests.gap(run.clock, 55, 60, .sourceFailed))))
        #expect(lost.contains(.capabilitiesChanged(Self.battery, .unavailable(.hardwareAbsent))))

        // Nothing is read now. The sampler sleeps until the minute: at once, or after the wakeup it had set for the
        // next read, whichever order the tasks of the pass at 60 s ran in, so the clock moves past that wakeup
        // without waiting for it. The battery comes back; the sampler finds out at the next minute and reads it.
        run.clock.advance(to: 65)
        await run.clock.waitForSleepers(until: [120])
        isPresent.withLock { $0 = true }
        run.clock.advance(to: 120)
        let back = await run.next(2)
        #expect(back.first == .capabilitiesChanged(Self.battery, Self.capabilities(BatteryFixtures.full)))
        guard case let .sampled(sample)? = back.last else {
            Issue.record("The battery was not read once it was back")
            return
        }
        #expect(sample.time == run.clock.date(120))
        #expect(sample.readings[MetricID(BatteryMetric.charge)] == .known(1))
        await run.stop()
    }
}
