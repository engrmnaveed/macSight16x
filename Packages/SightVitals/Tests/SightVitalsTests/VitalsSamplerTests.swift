// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

/// The sampler on a clock the tests move by hand. Each test waits until the sampler and any slow source are asleep
/// at the expected times before moving the clock, so every read happens at an exact instant.
@Suite(.timeLimit(.minutes(1)))
struct VitalsSamplerTests {
    static let cpu = MetricSourceID(rawValue: "cpu")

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

    @Test func `a slow source misses the slots it was busy for, and does not hold up another`() async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .milliseconds(2500))
        var run = await SamplerRun.start([CountingSource("cpu"), slow], watched: ["cpu", "slow"], clock: clock)
        #expect(await run.next(3).last == run.sampled("cpu", at: 0, value: 1))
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
            .missed(
                MetricSourceID(rawValue: "slow"),
                ObservationGap(from: clock.date(1), to: clock.date(2), reason: .fellBehind)
            ),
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
        let disk = MetricSourceID(rawValue: "disk")
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        for second in [1.0, 2.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [
                .missed(
                    disk,
                    ObservationGap(from: run.clock.date(second), to: run.clock.date(second), reason: .sourceFailed)
                ),
            ])
        }
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("disk", at: 3, value: 4)])

        #expect(await run.sampler.gaps(of: disk, since: .distantPast) == [
            ObservationGap(from: run.clock.date(1), to: run.clock.date(2), reason: .sourceFailed),
        ])
        await run.stop()
    }

    @Test func `an unavailable source is never read, and says why`() async {
        let battery = UnavailableSource("battery", reason: .hardwareAbsent)
        var run = await SamplerRun.start([battery, CountingSource("cpu")], watched: ["battery", "cpu"])
        let batteryID = MetricSourceID(rawValue: "battery")
        #expect(await run.next(3) == [
            .capabilitiesChanged(batteryID, .unavailable(.hardwareAbsent)),
            .capabilitiesChanged(Self.cpu, StandIn.coverage()),
            run.sampled("cpu", at: 0, value: 1),
        ])
        for second in [1.0, 2.0] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }
        await run.clock.waitForSleepers(until: [3])

        #expect(await battery.reads == 0)
        #expect(await run.sampler.capabilities(of: batteryID) == .unavailable(.hardwareAbsent))
        #expect(await run.sampler.capabilities()[batteryID]?.coverage(of: StandIn.value) == .unavailable)
        #expect(await run.sampler.latestSample(of: batteryID) == nil)
        #expect(await run.sampler.gaps(of: batteryID, since: .distantPast).isEmpty)
        await run.stop()
    }

    @Test func `a source that loses its interface is read no more`() async {
        let disk = ScriptedSource("disk", script: [nil, .unavailable(.interfaceMissing)])
        var run = await SamplerRun.start([disk], watched: ["disk"])
        let diskID = MetricSourceID(rawValue: "disk")
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1)
        #expect(await run.next(2) == [
            .missed(diskID, ObservationGap(from: run.clock.date(1), to: run.clock.date(1), reason: .sourceFailed)),
            .capabilitiesChanged(diskID, .unavailable(.interfaceMissing)),
        ])
        // The sampler wakes once more at the slot it had planned, finds nothing due, and sleeps for an hour.
        await run.clock.waitForSleepers(until: [2])
        run.clock.advance(to: 2)
        await run.clock.waitForSleepers(until: [3602])
        #expect(await disk.reads == 2)
        await run.stop()
    }

    @Test func `a source that becomes available is read from its next slot`() async {
        let source = SwitchableSource("gpu", isAvailable: false)
        var run = await SamplerRun.start([source], watched: ["gpu"])
        let gpu = MetricSourceID(rawValue: "gpu")
        #expect(await run.next(1) == [.capabilitiesChanged(gpu, .unavailable(.interfaceMissing))])
        await run.clock.waitForSleepers(until: [3600])

        run.clock.advance(to: 2.5)
        await source.setAvailable(true)
        await run.sampler.refreshCapabilities(of: gpu)
        #expect(await run.next(1) == [.capabilitiesChanged(gpu, StandIn.coverage())])
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("gpu", at: 3, value: 1)])
        await run.stop()
    }

    @Test func `waking late skips the slots that passed, and reads once`() async {
        var run = await SamplerRun.start([CountingSource("cpu")], watched: ["cpu"])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        // As if the Mac slept from just after the start until 4.5 s.
        run.clock.advance(to: 4.5)
        #expect(await run.next(2) == [
            .missed(Self.cpu, ObservationGap(from: run.clock.date(1), to: run.clock.date(3), reason: .notRunning)),
            run.sampled("cpu", at: 4.5, value: 2),
        ])
        await run.clock.waitForSleepers(until: [5])
        await run.stop()
    }

    @Test func `a source with a slower rule of its own is read on that rule only`() async {
        let power = CountingSource("power", rule: SamplingRule(whileWatched: .seconds(5), otherwise: nil))
        var run = await SamplerRun.start([power])
        let powerID = MetricSourceID(rawValue: "power")
        #expect(await run.next(1).count == 1)
        // Not read at all while nobody watches it.
        await run.clock.waitForSleepers(until: [3600])

        run.clock.advance(to: 2.3)
        await run.sampler.setAttention(VitalsAttention(watched: [powerID]))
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
        #expect(await run.sampler.gaps(of: powerID, since: .distantPast).isEmpty)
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
        #expect(await second.next() == expected)
        await run.stop()
    }

    @Test func `a second run while one is running returns at once`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).count == 2)
        await run.sampler.run()
        await run.clock.waitForSleepers(until: [5])
        await run.stop()
    }
}

/// A sampler running on a manual clock, and its updates in the order they came.
struct SamplerRun {
    let clock: ManualClock
    let sampler: VitalsSampler<ManualClock>
    let task: Task<Void, Never>
    var updates: AsyncStream<VitalsUpdate>.Iterator

    static func start(
        _ sources: [any MetricSource],
        watched: Set<String> = [],
        clock: ManualClock = ManualClock()
    ) async -> SamplerRun {
        let sampler = VitalsSampler(sources: sources, clock: clock)
        await sampler.setAttention(VitalsAttention(watched: Set(watched.map { MetricSourceID(rawValue: $0) })))
        let updates = await sampler.updates().makeAsyncIterator()
        let task = Task { await sampler.run() }
        return SamplerRun(clock: clock, sampler: sampler, task: task, updates: updates)
    }

    /// The next updates, in the order they came.
    mutating func next(_ count: Int) async -> [VitalsUpdate] {
        var taken: [VitalsUpdate] = []
        while taken.count < count, let update = await updates.next() {
            taken.append(update)
        }
        return taken
    }

    /// What a stand-in source's read looks like when it began at this many seconds.
    func sampled(_ source: String, at seconds: Double, value: Double) -> VitalsUpdate {
        .sampled(MetricSample(
            source: MetricSourceID(rawValue: source),
            time: clock.date(seconds),
            readings: [StandIn.metric: .known(value)]
        ))
    }

    func stop() async {
        task.cancel()
        await task.value
    }
}

/// Reports itself unavailable until told otherwise.
actor SwitchableSource: MetricSource {
    nonisolated let id: MetricSourceID
    private var isAvailable: Bool
    private var reads = 0

    init(_ id: String, isAvailable: Bool) {
        self.id = MetricSourceID(rawValue: id)
        self.isAvailable = isAvailable
    }

    func setAvailable(_ available: Bool) {
        isAvailable = available
    }

    func capabilities() -> SourceCapabilities {
        isAvailable ? StandIn.coverage() : .unavailable(.interfaceMissing)
    }

    func sample() throws(SampleFailure) -> MetricReadings {
        guard isAvailable else { throw .unavailable(.interfaceMissing) }
        reads += 1
        return [StandIn.metric: .known(Double(reads))]
    }
}
