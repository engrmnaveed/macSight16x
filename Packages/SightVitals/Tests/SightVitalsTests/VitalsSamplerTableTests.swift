// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// A reading that the capabilities applied to its source do not allow never reaches a subscriber, the history or the
/// latest sample, so nothing published can contradict the table a subscriber has. The rest of the sample goes out.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerTableTests {
    static let other = MetricID(StandIn.other)
    static let both = SourceCapabilities(coverage: [StandIn.value: .exact, StandIn.other: .exact])

    static func sampled(_ run: SamplerRun, at seconds: Double, _ readings: MetricReadings) -> VitalsUpdate {
        .sampled(MetricSample(source: "disk", time: run.clock.date(seconds), readings: readings))
    }

    @Test func `a value for a metric the table leaves out is dropped, and the rest of the sample goes out`() async {
        // The source's table covers one metric. Its reads return two.
        let disk = TableSource("disk", readings: [StandIn.metric: .known(1), Self.other: .known(9)])
        var run = await SamplerRun.start([disk], watched: ["disk"])
        #expect(await run.next(2) == [
            .capabilitiesChanged("disk", StandIn.coverage()),
            Self.sampled(run, at: 0, [StandIn.metric: .known(1)]),
        ])
        #expect(await run.sampler.latestSample(of: "disk")?.readings == [StandIn.metric: .known(1)])
        #expect(await run.sampler.latest(of: Self.other) == nil)
        #expect(await run.sampler.points(of: Self.other, since: .distantPast).isEmpty)
        #expect(await run.sampler.metrics(of: "disk") == [StandIn.metric])

        // The source is out of step with its table, so it is asked again, at the next second: once, however many
        // reads drop a reading within the minute.
        for second in [1.0, 2.0, 3.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second, [StandIn.metric: .known(1)])])
        }
        await VitalsSamplerAskingTests.until(disk, askedTimes: 2)
        await run.clock.waitForSleepers(until: [4])
        #expect(await disk.asks == 2)
        #expect(await run.sampler.latest(of: Self.other) == nil)

        // Once the source reports that it covers the metric, the table is published first, and then the reading.
        await disk.set(table: Self.both)
        await run.sampler.refreshCapabilities(of: "disk")
        #expect(await run.next(1) == [.capabilitiesChanged("disk", Self.both)])
        run.clock.advance(to: 4)
        #expect(await run.next(1) == [Self.sampled(run, at: 4, [StandIn.metric: .known(1), Self.other: .known(9)])])
        #expect(await run.sampler.latest(of: Self.other)?.value == .known(9))
        await run.stop()
    }

    @Test func `not covered, said of a metric the table covers, is dropped too`() async {
        let readings: MetricReadings = [StandIn.metric: .unknown(.notCovered), Self.other: .unknown(.notReported)]
        let disk = TableSource("disk", table: Self.both, readings: readings)
        var run = await SamplerRun.start([disk], watched: ["disk"])
        // A covered metric the source did not get this time is `notReported`, and that goes out.
        #expect(await run.next(2) == [
            .capabilitiesChanged("disk", Self.both),
            Self.sampled(run, at: 0, [Self.other: .unknown(.notReported)]),
        ])
        #expect(await run.sampler.latest(of: StandIn.metric) == nil)
        await run.stop()
    }

    @Test func `not covered, said of a metric the table leaves out, agrees with the table and goes out`() async {
        let readings: MetricReadings = [StandIn.metric: .known(1), Self.other: .unknown(.notCovered)]
        let disk = TableSource("disk", readings: readings)
        var run = await SamplerRun.start([disk], watched: ["disk"])
        #expect(await run.next(2) == [
            .capabilitiesChanged("disk", StandIn.coverage()),
            Self.sampled(run, at: 0, readings),
        ])
        await run.clock.waitForSleepers(until: [1])
        // Nothing was dropped, so nothing more was asked.
        #expect(await disk.asks == 1)
        await run.stop()
    }

    @Test func `a sample that returns after its source became unavailable is dropped whole`() async throws {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        var run = await SamplerRun.start([gpu], watched: ["gpu"], clock: clock)
        #expect(await run.next(2) == [
            .capabilitiesChanged("gpu", StandIn.coverage()),
            run.sampled("gpu", at: 0, value: 1),
        ])
        // The read at one second is under way until a second and a half.
        await gpu.setReads(take: .milliseconds(500))
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        await clock.waitForSleepers(until: [1.5, 2])

        await gpu.set(table: .unavailable(.interfaceMissing))
        await run.sampler.refreshCapabilities(of: "gpu")
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", .unavailable(.interfaceMissing))])
        clock.advance(to: 1.5)
        // Until the sampler has taken the read's result, its schedule counts the read as in progress.
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: "gpu") != nil {
            await Task.yield()
        }
        #expect(await run.sampler.latestSample(of: "gpu") == nil)
        // Only the read at zero, made while the source could be read, was recorded.
        #expect(await run.sampler.latest(of: StandIn.metric)?.time == run.clock.date(0))

        // The read that came too late does not make the source look well: it is still unavailable, so it is still
        // asked at the minute. The next thing a subscriber hears of it is its table, not the late reading.
        try #require(await run.sampler.nextWake() == 60)
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [60])
        await gpu.set(table: StandIn.coverage())
        clock.advance(to: 60)
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", StandIn.coverage())])
        await run.stop()
    }
}
