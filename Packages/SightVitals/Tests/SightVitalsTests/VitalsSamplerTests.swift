// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

/// The sampler on a clock the tests move by hand. Each test waits until the sampler and any slow source are asleep
/// at the expected times before moving the clock, so every read happens at an exact instant.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerTests {
    static let cpu: MetricSourceID = "cpu"

    static func gap(_ clock: ManualClock, _ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap {
        ObservationGap(from: clock.date(from), to: clock.date(to), reason: reason)!
    }

    // MARK: - Rates

    @Test func `nobody watching: a read at the start, then every five seconds`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2) == [
            .capabilitiesChanged(Self.cpu, StandIn.coverage()),
            run.sampled("cpu", at: 0, value: 1),
        ])
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("cpu", at: 5, value: 2)])
        await run.clock.waitForSleepers(until: [10])

        #expect(await run.sampler.latest(of: StandIn.metric) == MetricPoint(time: run.clock.date(5), value: .known(2)))
        #expect(await run.sampler.points(of: StandIn.metric, last: 5).map(\.value) == [.known(1), .known(2)])
        #expect(await run.sampler.points(of: StandIn.metric, since: run.clock.date(1)).count == 1)
        #expect(await run.sampler.latestSample(of: Self.cpu)?.time == run.clock.date(5))

        // Consumers read the same through the protocol.
        let provider: any VitalsProvider = run.sampler
        #expect(await provider.capabilities(of: Self.cpu) == StandIn.coverage())
        #expect(await provider.latest(of: StandIn.metric)?.value == .known(2))
        #expect(await provider.metrics(of: Self.cpu) == [StandIn.metric])
        #expect(await provider.metrics(of: "disk").isEmpty)
        await run.stop()
    }

    @Test func `watched, then not, then watched again: no slot lost or read twice`() async {
        var run = await SamplerRun.start([CountingSource("cpu")], watched: ["cpu"])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("cpu", at: 1, value: 2)])
        await run.clock.waitForSleepers(until: [2])

        // Nobody watching from one second on: the next read is at the next five-second slot.
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 2)
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("cpu", at: 5, value: 3)])
        await run.clock.waitForSleepers(until: [10])

        // Watched again at 6.3 s: the sampler wakes for the next whole second instead of waiting for ten.
        run.clock.advance(to: 6.3)
        await run.sampler.setAttention(VitalsAttention(watched: [Self.cpu]))
        await run.clock.waitForSleepers(until: [7])
        run.clock.advance(to: 7)
        #expect(await run.next(1) == [run.sampled("cpu", at: 7, value: 4)])
        await run.clock.waitForSleepers(until: [8])

        #expect(await run.sampler.points(of: StandIn.metric, since: .distantPast).map(\.time) == [0, 1, 5, 7].map {
            run.clock.date($0)
        })
        #expect(await run.sampler.gaps(of: Self.cpu, since: .distantPast).isEmpty)
        await run.stop()
    }

    @Test func `a source with a slower rule of its own is read on that rule only`() async {
        let power = CountingSource("power", rule: SamplingRule(whileWatched: .seconds(5), otherwise: nil))
        var run = await SamplerRun.start([power])
        #expect(await run.next(1).count == 1)
        // Not read at all while nobody watches it.
        await run.clock.waitForSleepers(until: [3600])

        run.clock.advance(to: 2.3)
        await run.sampler.setAttention(VitalsAttention(watched: ["power"]))
        for second in [5.0, 10.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("power", at: second, value: second / 5)])
        }
        await run.clock.waitForSleepers(until: [15])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 15)
        await run.clock.waitForSleepers(until: [3615])
        #expect(await power.reads == 2)
        #expect(await run.sampler.gaps(of: "power", since: .distantPast).isEmpty)
        await run.stop()
    }

    // MARK: - Slow, failing and unavailable sources

    @Test func `a slow source misses the slots it was busy for, and does not hold up another`() async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .milliseconds(2500))
        var run = await SamplerRun.start([CountingSource("cpu"), slow], watched: ["cpu", "slow"], clock: clock)
        // The two sources answer in no fixed order, and each is read as soon as it has answered.
        #expect(await run.next(3).contains(run.sampled("cpu", at: 0, value: 1)))
        await clock.waitForSleepers(until: [1, 2.5])

        clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("cpu", at: 1, value: 2)])
        await clock.waitForSleepers(until: [2, 2.5])
        clock.advance(to: 2)
        #expect(await run.next(1) == [run.sampled("cpu", at: 2, value: 3)])
        await clock.waitForSleepers(until: [2.5, 3])

        // The read that began at 0 s ends at 2.5 s. Slots 1 and 2 came while it ran.
        clock.advance(to: 2.5)
        #expect(await run.next(2) == [
            run.sampled("slow", at: 0, value: 1),
            .missed("slow", Self.gap(clock, 1, 3, .fellBehind)),
        ])
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("cpu", at: 3, value: 4)])
        await clock.waitForSleepers(until: [4, 5.5])
        #expect(await slow.reads == 2)
        await run.stop()
    }

    @Test func `failed reads are a gap, and the next slot tries again`() async {
        let failing = ScriptedSource("disk", script: [nil, .readFailed, .readFailed, nil])
        var run = await SamplerRun.start([failing], watched: ["disk"])
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        for second in [1.0, 2.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            await run.untilFailed("disk", at: second)
        }
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        #expect(await run.next(3) == [
            .missed("disk", Self.gap(run.clock, 1, 2, .sourceFailed)),
            .missed("disk", Self.gap(run.clock, 2, 3, .sourceFailed)),
            run.sampled("disk", at: 3, value: 4),
        ])

        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [Self.gap(run.clock, 1, 3, .sourceFailed)])
        await run.stop()
    }

    @Test func `failures do not merge across time the source was not asked`() async {
        let rule = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        let power = ScriptedSource("power", rule: rule, script: [nil, .readFailed, .readFailed])
        var run = await SamplerRun.start([power], watched: ["power"])
        #expect(await run.next(2).last == run.sampled("power", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        await run.untilFailed("power", at: 5)

        await run.clock.waitForSleepers(until: [10])
        run.clock.advance(to: 7)
        await run.sampler.setAttention(.background)
        #expect(await run.next(1) == [.missed("power", Self.gap(run.clock, 5, 7, .sourceFailed))])
        run.clock.advance(to: 10)
        // Nothing is read now. The source's last read failed, so the sampler wakes at the minute to ask it again.
        await run.clock.waitForSleepers(until: [60])
        run.clock.advance(to: 1800)
        await run.sampler.setAttention(VitalsAttention(watched: ["power"]))
        await run.untilFailed("power", at: 1800)
        run.clock.advance(to: 1805)
        #expect(await run.next(1) == [.missed("power", Self.gap(run.clock, 1800, 1805, .sourceFailed))])

        #expect(await run.sampler.gaps(of: "power", since: .distantPast) == [
            Self.gap(run.clock, 5, 7, .sourceFailed),
            Self.gap(run.clock, 1800, 1805, .sourceFailed),
        ])
        await run.stop()
    }

    @Test func `failures do not merge across time the source was unavailable`() async {
        let source = SwitchableSource("gpu", isAvailable: true)
        var run = await SamplerRun.start([source], watched: ["gpu"])
        #expect(await run.next(2).last == run.sampled("gpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        await source.setFailsReads(true)
        run.clock.advance(to: 1)
        await run.untilFailed("gpu", at: 1)

        await run.clock.waitForSleepers(until: [2])
        run.clock.advance(to: 1.5)
        await source.setAvailable(false)
        await run.sampler.refreshCapabilities(of: "gpu")
        #expect(await run.next(1) == [.missed("gpu", Self.gap(run.clock, 1, 1.5, .sourceFailed))])
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", .unavailable(.interfaceMissing))])
        #expect(await run.sampler.latestSample(of: "gpu") == nil)
        run.clock.advance(to: 2)
        await run.clock.waitForSleepers(until: [60])

        run.clock.advance(to: 3.5)
        await source.setAvailable(true)
        await run.sampler.refreshCapabilities(of: "gpu")
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", StandIn.coverage())])
        await run.clock.waitForSleepers(until: [4])
        run.clock.advance(to: 4)
        await run.untilFailed("gpu", at: 4)
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [.missed("gpu", Self.gap(run.clock, 4, 5, .sourceFailed))])

        #expect(await run.sampler.gaps(of: "gpu", since: .distantPast) == [
            Self.gap(run.clock, 1, 1.5, .sourceFailed),
            Self.gap(run.clock, 4, 5, .sourceFailed),
        ])
        await run.stop()
    }

    @Test func `an unavailable source is never read, and says why`() async {
        let battery = UnavailableSource("battery", reason: .hardwareAbsent)
        var run = await SamplerRun.start([battery, CountingSource("cpu")], watched: ["battery", "cpu"])
        // The two sources answer in no fixed order.
        let started = await run.next(3)
        #expect(started.contains(.capabilitiesChanged("battery", .unavailable(.hardwareAbsent))))
        #expect(started.contains(.capabilitiesChanged(Self.cpu, StandIn.coverage())))
        #expect(started.contains(run.sampled("cpu", at: 0, value: 1)))
        for second in [1.0, 2.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }
        await run.clock.waitForSleepers(until: [3])

        #expect(await battery.reads == 0)
        #expect(await run.sampler.capabilities(of: "battery") == .unavailable(.hardwareAbsent))
        #expect(await run.sampler.capabilities()["battery"]?.coverage(of: StandIn.value) == .unavailable)
        #expect(await run.sampler.latestSample(of: "battery") == nil)
        #expect(await run.sampler.gaps(of: "battery", since: .distantPast).isEmpty)
        await run.stop()
    }

    @Test func `a source that loses its interface is read no more, until it is asked again`() async {
        let disk = ScriptedSource("disk", script: [nil, .unavailable(.interfaceMissing)])
        var run = await SamplerRun.start([disk], watched: ["disk"])
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1.25)
        #expect(await run.next(2) == [
            .missed("disk", Self.gap(run.clock, 1, 1.25, .sourceFailed)),
            .capabilitiesChanged("disk", .unavailable(.interfaceMissing)),
        ])
        #expect(await run.sampler.latestSample(of: "disk") == nil)
        // The sampler wakes once more at the slot it had planned, finds nothing due, and sleeps until the minute,
        // when it asks the source again.
        await run.clock.waitForSleepers(until: [2])
        run.clock.advance(to: 2)
        await run.clock.waitForSleepers(until: [60])
        #expect(await disk.reads == 2)
        await run.stop()
    }

    @Test func `a source that becomes available is read from its next slot`() async {
        let source = SwitchableSource("gpu", isAvailable: false)
        var run = await SamplerRun.start([source], watched: ["gpu"])
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", .unavailable(.interfaceMissing))])
        await run.clock.waitForSleepers(until: [60])

        run.clock.advance(to: 2.5)
        await source.setAvailable(true)
        await run.sampler.refreshCapabilities(of: "gpu")
        #expect(await run.next(1) == [.capabilitiesChanged("gpu", StandIn.coverage())])
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("gpu", at: 3, value: 1)])
        await run.stop()
    }

    @Test func `an older answer about capabilities never replaces a newer one`() async {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        var run = await SamplerRun.start([gpu], watched: ["gpu"], clock: clock)
        #expect(await run.next(2).last == run.sampled("gpu", at: 0, value: 1))
        // The next request starts at one second and takes three: it answers at four, with what the source could
        // tell at one.
        await gpu.setAsks(from: 2, take: .seconds(3))
        await clock.waitForSleepers(until: [1])
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "gpu") }
        clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("gpu", at: 1, value: 1)])
        await VitalsSamplerAskingTests.until(gpu, askedTimes: 2)

        // Meanwhile a read finds the source cannot be read: a newer answer, which is applied.
        await gpu.setReadsUnavailable(.interfaceMissing)
        await clock.waitForSleepers(until: [2, 4])
        clock.advance(to: 2.25)
        #expect(await run.next(2) == [
            .missed("gpu", Self.gap(clock, 2, 2.25, .sourceFailed)),
            .capabilitiesChanged("gpu", .unavailable(.interfaceMissing)),
        ])

        // The older answer, available, comes at four and changes nothing. The sampler, which had planned a read at
        // three, finds nothing to do then and sleeps until the request's deadline.
        await clock.waitForSleepers(until: [3, 4])
        clock.advance(to: 3)
        await clock.waitForSleepers(until: [4, 16])
        clock.advance(to: 4)
        await refresh.wait()
        #expect(refresh.hasReturned)
        #expect(await run.sampler.capabilities(of: "gpu") == .unavailable(.interfaceMissing))
        #expect(await gpu.reads == 3)
        await run.stop()
    }
}
