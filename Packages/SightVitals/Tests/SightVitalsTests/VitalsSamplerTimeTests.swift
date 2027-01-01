// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

/// The sampler and time: what each read is told about the previous one, late wakeups, the last hour, and stopping and
/// starting. On a clock the tests move by hand, as in `VitalsSamplerTests`.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerTimeTests {
    // MARK: - The read context

    @Test func `each read is told the time since the previous one, across a change of rate`() async {
        let clock = ManualClock()
        let counter = CounterSource("net", clock: clock)
        var run = await SamplerRun.start([counter], clock: clock)
        #expect(await run.next(2).count == 2)
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 5)
        #expect(await run.next(1).count == 1)
        clock.advance(to: 6.3)
        await run.sampler.setAttention(VitalsAttention(watched: ["net"]))
        for second in [7.0, 8.0] {
            await clock.waitForSleepers(until: [second])
            clock.advance(to: second)
            #expect(await run.next(1).count == 1)
        }

        #expect(await counter.contexts == [
            SampleContext(time: clock.date(0), sincePrevious: nil, isContinuous: false),
            SampleContext(time: clock.date(5), sincePrevious: .seconds(5), isContinuous: true),
            SampleContext(time: clock.date(7), sincePrevious: .seconds(2), isContinuous: true),
            SampleContext(time: clock.date(8), sincePrevious: .seconds(1), isContinuous: true),
        ])
        #expect(await run.sampler.points(of: CounterSource.metric, since: .distantPast).map(\.value) == [
            .unknown(.notReported), .known(100), .known(100), .known(100),
        ])
        await run.stop()
    }

    @Test func `a rate is never averaged across time the source was not read`() async {
        let clock = ManualClock()
        let rule = SamplingRule(whileWatched: .seconds(1), otherwise: nil)
        let counter = CounterSource("net", clock: clock, rule: rule)
        var run = await SamplerRun.start([counter], watched: ["net"], clock: clock)
        #expect(await run.next(2).count == 2)
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        #expect(await run.next(1).count == 1)

        // Not asked from 1.5 s to 3.2 s.
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 1.5)
        await run.sampler.setAttention(.background)
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [3602])
        clock.advance(to: 3.2)
        await run.sampler.setAttention(VitalsAttention(watched: ["net"]))
        for second in [4.0, 5.0] {
            await clock.waitForSleepers(until: [second])
            clock.advance(to: second)
            #expect(await run.next(1).count == 1)
        }

        // A late wakeup: the Mac sleeps from just after 5 s until 7.5 s.
        await clock.waitForSleepers(until: [6])
        clock.advance(to: 7.5)
        #expect(await run.next(2).count == 2)

        let contexts = await counter.contexts
        #expect(contexts.map(\.sincePrevious) == [nil, .seconds(1), .seconds(3), .seconds(1), .milliseconds(2500)])
        #expect(contexts.map(\.isContinuous) == [false, true, false, true, false])
        #expect(await run.sampler.points(of: CounterSource.metric, since: .distantPast).map(\.value) == [
            .unknown(.notReported), .known(100), .unknown(.notReported), .known(100), .unknown(.notReported),
        ])
        await run.stop()
    }

    // MARK: - Time

    @Test func `waking late skips the slots that passed, and reads once`() async {
        var run = await SamplerRun.start([CountingSource("cpu")], watched: ["cpu"])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        // As if the Mac slept from just after the start until 4.5 s.
        run.clock.advance(to: 4.5)
        #expect(await run.next(2) == [
            .missed(VitalsSamplerTests.cpu, VitalsSamplerTests.gap(run.clock, 1, 4, .notRunning)),
            run.sampled("cpu", at: 4.5, value: 2),
        ])
        await run.clock.waitForSleepers(until: [5])
        await run.stop()
    }

    @Test func `nothing older than an hour is returned, even when nothing new was recorded`() async {
        let power = CountingSource("power", rule: SamplingRule(whileWatched: .seconds(1), otherwise: nil))
        var run = await SamplerRun.start([power], watched: ["power"])
        #expect(await run.next(2).last == run.sampled("power", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 1)
        await run.clock.waitForSleepers(until: [3601])

        run.clock.advance(to: 3599.5)
        #expect(await run.sampler.latest(of: StandIn.metric) != nil)
        #expect(await run.sampler.metrics(of: "power") == [StandIn.metric])
        run.clock.advance(to: 3600)
        #expect(await run.sampler.latest(of: StandIn.metric) == nil)
        #expect(await run.sampler.metrics(of: "power").isEmpty)
        #expect(await run.sampler.points(of: StandIn.metric, last: 10).isEmpty)
        #expect(await run.sampler.points(of: StandIn.metric, since: .distantPast).isEmpty)
        #expect(await run.sampler.latestSample(of: "power") == nil)
        let provider: any VitalsProvider = run.sampler
        #expect(await provider.chartPoints(of: StandIn.metric, startingAt: run.clock.date(0)).count == 1)
        await run.sampler.eraseHistory()
        #expect(await provider.chartPoints(of: StandIn.metric, startingAt: run.clock.date(0)).isEmpty)
        await run.stop()
    }

    // MARK: - Stopping and starting

    @Test func `a run started right after a stop takes over once the first has ended`() async {
        var run = await SamplerRun.start([CountingSource("cpu")], watched: ["cpu"])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("cpu", at: 1, value: 2)])
        await run.clock.waitForSleepers(until: [2])

        run.clock.advance(to: 1.5)
        run.restartAtOnce()
        #expect(await run.next(2) == [
            .missed(VitalsSamplerTests.cpu, VitalsSamplerTests.gap(run.clock, 1, 1.5, .notRunning)),
            run.sampled("cpu", at: 1.5, value: 3),
        ])
        await run.clock.waitForSleepers(until: [2.5])
        await run.stop()
    }

    @Test func `a run started while a read is in progress takes over when the read returns`() async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .milliseconds(2500))
        var run = await SamplerRun.start([slow], watched: ["slow"], clock: clock)
        #expect(await run.next(1).count == 1)
        await clock.waitForSleepers(until: [1, 2.5])

        // Cancelling ends the read in progress at once; it is kept, and then the new run starts.
        clock.advance(to: 0.5)
        run.restartAtOnce()
        #expect(await run.next(2) == [
            run.sampled("slow", at: 0, value: 1),
            .missed("slow", VitalsSamplerTests.gap(clock, 0, 0.5, .notRunning)),
        ])
        await clock.waitForSleepers(until: [1.5, 3])
        #expect(await slow.reads == 2)
        await run.stop()
    }

    @Test func `a restart records the time the sampler was not running`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("cpu", at: 5, value: 2)])
        await run.clock.waitForSleepers(until: [10])
        await run.stop()

        run.clock.advance(to: 100)
        run.start()
        #expect(await run.next(2) == [
            .missed(VitalsSamplerTests.cpu, VitalsSamplerTests.gap(run.clock, 5, 100, .notRunning)),
            run.sampled("cpu", at: 100, value: 3),
        ])
        #expect(await run.sampler.points(of: StandIn.metric, since: .distantPast).map(\.time) == [0, 5, 100].map {
            run.clock.date($0)
        })
        #expect(await run.sampler.gaps(of: VitalsSamplerTests.cpu, since: .distantPast) == [VitalsSamplerTests.gap(
            run.clock,
            5,
            100,
            .notRunning
        )])
        await run.clock.waitForSleepers(until: [105])
        await run.stop()
    }

    @Test func `a second run waits, and a cancelled one leaves the first running`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).count == 2)
        let sampler = run.sampler
        let second = Task { await sampler.run() }
        second.cancel()
        await second.value
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("cpu", at: 5, value: 2)])
        await run.stop()
    }

    @Test func `each subscriber gets every update`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        var second = await run.sampler.updates().makeAsyncIterator()
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        let expected = run.sampled("cpu", at: 5, value: 2)
        #expect(await run.next(1) == [expected])
        // The source's first facts read, which finds none, may be published after the second subscriber came.
        var update = await second.next()
        while case .factsChanged = update {
            update = await second.next()
        }
        #expect(update == expected)
        await run.stop()
    }
}
