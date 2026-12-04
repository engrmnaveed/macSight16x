// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// The battery source in a sampler, on the test's clock: what the sampler's second pass (M1-20) gives a source that
/// reported its coverage once. Power source snapshots are the fixtures'; nothing reads this Mac.
@Suite(.timeLimit(.minutes(1)))
struct BatterySamplerTests {
    static let battery = BatteryMetric.source
    static let voltage = MetricID(BatteryMetric.voltage)

    static func capabilities(_ fixture: [String: Any]) -> SourceCapabilities {
        SourceCapabilities(
            coverage: BatteryCoverage.coverage(of: BatteryFixtures.battery(fixture)),
            rule: PowerSourcesRead.rule
        )
    }

    @Test func `a key the battery publishes later is covered and read without a restart`() async {
        let script = ScriptedPowerSources(
            BatteryFixtures.snapshot([BatteryFixtures.full]),
            BatteryFixtures.snapshot([BatteryFixtures.everyKey])
        )
        var run = await SamplerRun.start([BatterySource(reads: script.read)], watched: [Self.battery])
        #expect(await run.next(1) == [.capabilitiesChanged(Self.battery, Self.capabilities(BatteryFixtures.full))])

        // The first read shows a voltage the reported coverage leaves out. The reading is held back, the source
        // says its coverage changed, and the sampler asks again.
        let after = await run.next(2)
        let covered = Self.capabilities(BatteryFixtures.everyKey)
        #expect(after.contains(.capabilitiesChanged(Self.battery, covered)))
        let first = after.compactMap { update -> MetricSample? in
            guard case let .sampled(sample) = update else { return nil }
            return sample
        }
        #expect(first.count == 1)
        #expect(first.first?.time == run.clock.date(0))
        #expect(first.first?.readings[Self.voltage] == nil)
        #expect(first.first?.readings[MetricID(BatteryMetric.charge)] == .known(0.72))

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
            #expect(await run.next(1) == [
                .missed(Self.battery, VitalsSamplerTests.gap(run.clock, slot, slot + 5, .sourceFailed)),
            ])
            await run.clock.waitForSleepers(until: [slot + 5])
        }
        #expect(await run.sampler.capabilities(of: Self.battery)?.isAvailable == true)
        run.clock.advance(to: 60)
        let lost = await run.next(2)
        #expect(lost.contains(.missed(Self.battery, VitalsSamplerTests.gap(run.clock, 60, 65, .sourceFailed))))
        #expect(lost.contains(.capabilitiesChanged(Self.battery, .unavailable(.hardwareAbsent))))

        // Nothing is read now: the wakeup that was set for the next read finds none to make. The battery comes
        // back; the sampler finds out at the next minute and reads it.
        await run.clock.waitForSleepers(until: [65])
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
