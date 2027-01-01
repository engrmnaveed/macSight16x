// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The temperature source in a sampler, on the test's clock and made-up sensors.
@Suite(.timeLimit(.minutes(10)))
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

    /// Returns once no request to the source is under way. A look waits its turn on the source's own queue, and one
    /// that is cancelled there asks for nothing. So a test that expects no look waits for this first: otherwise
    /// stopping the run could hide one that was on its way.
    static func settled(_ run: SamplerRun) async {
        while !Task.isCancelled, await run.sampler.capabilityAsks.isUnderWay(id) {
            await Task.yield()
        }
    }

    @Test func `from launch to quit with nobody looking, nothing at all is asked of the HID event system`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let reader = OffPoolReader(label: "test")
        var run = await SamplerRun.start([CountingSource("cpu"), TemperatureSource(find: sensors.find, reads: reader)])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await Self.settled(run)
        #expect(sensors.asked.isNothing)
        for second in stride(from: 5.0, through: 120, by: 5) {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            _ = await run.next(1)
        }
        // The Mac slept for an hour, and every source that may be asked is asked again.
        await run.clock.waitForSleepers(until: [125])
        run.clock.advance(to: 3720)
        await run.clock.waitForSleepers(until: [3725])
        // A screen asks what the sources can tell, and Sight is stopped and started again.
        #expect(await run.sampler.capabilities(of: Self.id) == nil)
        await Self.settled(run)
        await run.stop()
        run.start()
        await run.clock.waitForSleepers(until: [3725])
        await Self.settled(run)
        await run.stop()
        await reader.drained()
        #expect(sensors.asked.isNothing)
        #expect(await run.sampler.capabilities(of: Self.id) == nil)
    }

    /// A run that knows the source from the run before has more to go by.
    @Test func `a run with nobody looking asks for nothing when the run before it did`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let reader = OffPoolReader(label: "test")
        let source = TemperatureSource(find: sensors.find, reads: reader)
        var run = await SamplerRun.start([source], watched: [Self.id])
        #expect(await run.next(2) == [.capabilitiesChanged(Self.id, Self.every), Self.sampled(run, at: 0)])
        await run.stop()
        await run.sampler.setAttention(.background)
        await reader.drained()
        #expect(sensors.asked.matching.count == 1)
        #expect(sensors.held == 0)

        run.start()
        await run.clock.waitForSleepers(until: [3600])
        run.clock.advance(to: 3600)
        await run.clock.waitForSleepers(until: [7200])
        await Self.settled(run)
        await run.stop()
        await reader.drained()
        #expect(sensors.asked.matching.count == 1)
    }

    /// A look made when the source is, in a task of its own, could come after any test has stopped looking. And no
    /// ordinary test may make the source as the app does, since that one asks this Mac. So the code of both
    /// initializers is compared whole, with what the source holds from the start: it keeps what it is given and does
    /// nothing.
    @Test func `making the source, as the app does or as a test does, asks for nothing`() throws {
        let file = DeviceRegistryTests.sources.appending(path: "Temperature/TemperatureSource.swift")
        let code = try DeviceRegistryTests.code(of: file)
        let start = try #require(code.range(of: "    private let find: HIDEventSystem.Finder"))
        let end = try #require(code.range(of: "    public func connect("))
        #expect(code[start.lowerBound ..< end.lowerBound] == Self.making)
    }

    private static let making = """
        private let find: HIDEventSystem.Finder
        private let pause: Duration
        private let reads: OffPoolReader
        private var latest = LatestCapabilities()
        private var requests: SourceRequests?
        private var sensors = CountedSensors()
        private var beginnings = 0
        private var readsSinceTrouble = readsBetweenRequests
        private var readsSinceLook = 0
        public init() {
            self.init(find: { HIDEventSystem.services(matching: $0) }, pause: .milliseconds(250))
        }
        init(
            find: @escaping HIDEventSystem.Finder,
            pause: Duration = .zero,
            reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.temperature")
        ) {
            self.find = find
            self.pause = pause
            self.reads = reads
        }

    """

    @Test func `it looks when first watched, reads every two seconds, and lets go ten seconds after`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let reader = OffPoolReader(label: "test")
        var run = await SamplerRun.start([TemperatureSource(find: sensors.find, reads: reader)])
        await run.clock.waitForSleepers(until: [3600])
        await Self.settled(run)
        run.clock.advance(to: 100.5)
        #expect(sensors.asked.isNothing)

        await run.sampler.setAttention(VitalsAttention(watched: [Self.id]))
        #expect(await run.next(1) == [.capabilitiesChanged(Self.id, Self.every)])
        for second in [101.0, 102, 104] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second)])
        }
        // One look, then three reads.
        #expect(sensors.asked.matching.count == 1)
        #expect(sensors.asked.values.count == 49 * 4)

        await run.clock.waitForSleepers(until: [106])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 106)
        await run.clock.waitForSleepers(until: [114])
        await reader.drained()
        #expect(sensors.held == 49)
        run.clock.advance(to: 114)
        // The system's client goes with the last service.
        while !Task.isCancelled, sensors.held > 0 {
            await Task.yield()
        }
        await run.clock.waitForSleepers(until: [3714])
        await Self.settled(run)
        #expect(sensors.asked.matching.count == 1)
        #expect(sensors.asked.values.count == 49 * 4)

        run.clock.advance(to: 200.5)
        await run.sampler.setAttention(VitalsAttention(watched: [Self.id]))
        await run.clock.waitForSleepers(until: [201])
        run.clock.advance(to: 201)
        #expect(await run.next(1) == [Self.sampled(run, at: 201)])
        #expect(sensors.asked.matching.count == 2)
        await run.stop()
        await reader.drained()
        #expect(sensors.held == 0)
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
        await run.untilFailed(Self.id, at: 2)
        await Self.answered(2, by: run)
        #expect(sensors.asked.matching.count == 1 + TemperatureSource.attempts)

        // The sensors come back under new handles. Until the source is asked again, about a minute on, the reads go on
        // asking the old ones; the read at the minute itself can come before the answer or after it.
        sensors.replace(with: TemperatureFixtures.all)
        // The sampler looks once more, a second later, for what sources ask of it.
        await run.clock.waitForSleepers(until: [3])
        run.clock.advance(to: 3)
        for second in stride(from: 4.0, through: 60, by: 2) {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            let gap = VitalsSamplerTests.gap(run.clock, second - 2, second, .sourceFailed)
            #expect(await run.next(1) == [.missed(Self.id, gap)])
            if second < 60 {
                await run.untilFailed(Self.id, at: second)
            }
        }
        await Self.answered(3, by: run)
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: Self.id) != nil {
            await Task.yield()
        }
        run.clock.advance(to: 62)
        #expect(await run.next(2).last == Self.sampled(run, at: 62))
        await run.stop()
    }

    @Test func `sensors missing when first watched are found at the minute, and not looked for with nobody watching`(
    ) async {
        let sensors = ScriptedSensors([])
        var run = await SamplerRun.start([TemperatureSource(find: sensors.find)], watched: [Self.id])
        #expect(await run.next(1) == [.capabilitiesChanged(Self.id, .unavailable(.interfaceMissing))])

        await run.clock.waitForSleepers(until: [60])
        run.clock.advance(to: 50)
        await run.sampler.setAttention(.background)
        await run.clock.waitForSleepers(until: [60])
        run.clock.advance(to: 60)
        await run.clock.waitForSleepers(until: [3660])
        await Self.settled(run)
        #expect(sensors.asked.matching.count == TemperatureSource.attempts)

        await run.sampler.setAttention(VitalsAttention(watched: [Self.id]))
        await Self.answered(2, by: run)
        #expect(sensors.asked.matching.count == 2 * TemperatureSource.attempts)
        await run.clock.waitForSleepers(until: [120])
        sensors.replace(with: TemperatureFixtures.all)
        run.clock.advance(to: 120)
        #expect(await run.next(2) == [.capabilitiesChanged(Self.id, Self.every), Self.sampled(run, at: 120)])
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
