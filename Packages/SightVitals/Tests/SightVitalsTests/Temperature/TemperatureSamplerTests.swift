// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The temperature source in a sampler, on the test's clock and made-up sensors.
@Suite(.timeLimit(.minutes(1)))
struct TemperatureSamplerTests {
    static let id = TemperatureMetric.source
    static let every = TemperatureSourceTests.every

    static func sampled(_ run: SamplerRun, at seconds: Double) -> VitalsUpdate {
        .sampled(MetricSample(source: id, time: run.clock.date(seconds), readings: TemperatureSourceTests.readings))
    }

    /// Returns once the source has answered this many of the run's requests for its capabilities.
    static func answered(_ requests: Int, by run: SamplerRun) async {
        while !Task.isCancelled, await !run.sampler.capabilityAsks.hasEnded(requests, to: id) {
            await Task.yield()
        }
    }

    @Test func `while watched it is read every two seconds, and an hour with nobody looking reads nothing`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        var run = await SamplerRun.start([TemperatureSource(find: sensors.find)])
        #expect(await run.next(1) == [.capabilitiesChanged(Self.id, Self.every)])
        // Asked once at the start what it can tell, which reads each named sensor once. Nothing after that.
        await run.clock.waitForSleepers(until: [3600])
        #expect(sensors.asked.values.count == 49)

        await run.sampler.setAttention(VitalsAttention(watched: [Self.id]))
        #expect(await run.next(1) == [Self.sampled(run, at: 0)])
        for second in [2.0, 4.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second)])
        }

        await run.clock.waitForSleepers(until: [6])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 6)
        await run.clock.waitForSleepers(until: [3606])
        #expect(sensors.asked.values.count == 49 * 4)
        await run.stop()
    }

    @Test func `sensors that go are a gap, and are found again without a restart`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        var run = await SamplerRun.start([TemperatureSource(find: sensors.find)], watched: [Self.id])
        #expect(await run.next(2) == [.capabilitiesChanged(Self.id, Self.every), Self.sampled(run, at: 0)])

        // The first read that fails has the source asked again at once, and that finds nothing either: three looks
        // beside the one at launch.
        await run.clock.waitForSleepers(until: [2])
        sensors.replace(with: nil)
        run.clock.advance(to: 2)
        #expect(await run.next(1) == [.missed(Self.id, VitalsSamplerTests.gap(run.clock, 2, 4, .sourceFailed))])
        await Self.answered(2, by: run)
        #expect(sensors.asked.matching.count == 1 + TemperatureSource.attempts)

        // The sensors come back under new handles. Until the source is asked again, about a minute on, the reads go on
        // asking the old ones; the read at the minute itself can come before the answer or after it.
        sensors.replace(with: TemperatureFixtures.all)
        // The sampler looks once more, a second later, for what sources ask of it.
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        for second in stride(from: 4.0, through: 62, by: 2) {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            let update = await run.next(1)
            if second < 60 {
                let gap = VitalsSamplerTests.gap(run.clock, second, second + 2, .sourceFailed)
                #expect(update == [.missed(Self.id, gap)])
            } else if second == 60 {
                await Self.answered(3, by: run)
            } else {
                #expect(update == [Self.sampled(run, at: 62)])
            }
        }
        await run.stop()
    }

    @Test func `sensors missing at launch are found at the minute`() async {
        let sensors = ScriptedSensors([])
        var run = await SamplerRun.start([TemperatureSource(find: sensors.find)], watched: [Self.id])
        #expect(await run.next(1) == [.capabilitiesChanged(Self.id, .unavailable(.interfaceMissing))])

        await run.clock.waitForSleepers(until: [60])
        sensors.replace(with: TemperatureFixtures.all)
        run.clock.advance(to: 60)
        #expect(await run.next(2) == [.capabilitiesChanged(Self.id, Self.every), Self.sampled(run, at: 60)])
        await run.stop()
    }

    @Test func `a read that never returns holds up neither another source nor the sampler's stop`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        // The request's look at the sensors never returns.
        let find: HIDEventSystem.Finder = { matching in
            stuck.block()
            return sensors.find(matching)
        }
        var run = await SamplerRun.start(
            [CountingSource("cpu"), TemperatureSource(find: find, reads: reader)],
            watched: ["cpu", Self.id]
        )
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await stuck.untilStarted()
        for second in [1.0, 2.0, 3.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }
        await run.stop()

        // Once the look returns, a new run finds the sensors.
        stuck.release()
        await reader.drained()
        stuck.release()
        run.start()
        let found = await run.next(3)
        #expect(found.contains(.capabilitiesChanged(Self.id, Self.every)))
        #expect(found.contains(Self.sampled(run, at: 3)))
        await run.stop()
    }
}
