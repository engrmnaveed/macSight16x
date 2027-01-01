// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The component power source in a sampler, on the test's clock and made-up counters.
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerSamplerTests {
    typealias Source = ComponentPowerSourceTests

    static let id = ComponentPowerMetric.source
    static let watched = VitalsAttention(watched: [id])

    static func sampled(
        _ run: SamplerRun, at seconds: Double, _ readings: MetricReadings = Source.readings
    ) -> VitalsUpdate {
        .sampled(MetricSample(source: id, time: run.clock.date(seconds), readings: readings))
    }

    /// Returns once no request to the source is under way: a look waits its turn on the source's own queue, and one
    /// that is cancelled there asks for nothing, so stopping the run could hide one that was on its way.
    static func settled(_ run: SamplerRun) async {
        while !Task.isCancelled, await run.sampler.capabilityAsks.isUnderWay(id) {
            await Task.yield()
        }
    }

    // MARK: - Nobody looks

    @Test func `from launch to quit with nobody looking, nothing at all is asked of macOS`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        let reader = OffPoolReader(label: "test")
        let source = ComponentPowerSource(subscribe: reports.subscribe, reads: reader)
        var run = await SamplerRun.start([CountingSource("cpu"), source])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await Self.settled(run)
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
        #expect(reports.asked.isNothing)
        #expect(await run.sampler.capabilities(of: Self.id) == nil)
    }

    /// A run that knows the source from the run before has more to go by.
    @Test func `a run with nobody looking asks for nothing when the run before it did`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        let reader = OffPoolReader(label: "test")
        let source = ComponentPowerSource(subscribe: reports.subscribe, reads: reader)
        var run = await SamplerRun.start([source], watched: [Self.id])
        #expect(await run.next(2) == [
            .capabilitiesChanged(Self.id, Source.every), Self.sampled(run, at: 0, Source.allUnknown),
        ])
        await run.stop()
        await run.sampler.setAttention(.background)
        await reader.drained()
        // Two of the look, which waits for the counters to move, and one of the read.
        #expect(reports.asked.reports == 3)
        #expect(reports.held == 0)

        run.start()
        await run.clock.waitForSleepers(until: [3600])
        run.clock.advance(to: 3600)
        await run.clock.waitForSleepers(until: [7200])
        await Self.settled(run)
        await run.stop()
        await reader.drained()
        #expect(reports.asked.groups.count == 1)
        #expect(reports.asked.reports == 3)
    }

    /// A look made when the source is, in a task of its own, could come after any test has stopped looking. And no
    /// ordinary test may make the source as the app does, since that one asks this Mac. So the code of both
    /// initializers is compared whole, with what the source holds from the start: it keeps what it is given and does
    /// nothing.
    @Test func `making the source, as the app does or as a test does, asks for nothing`() throws {
        let file = DeviceRegistryTests.sources.appending(path: "ComponentPower/ComponentPowerSource.swift")
        let code = try DeviceRegistryTests.code(of: file)
        let start = try #require(code.range(of: "    private let subscribe: ReportLibrary.Opener"))
        let end = try #require(code.range(of: "    public func connect("))
        #expect(code[start.lowerBound ..< end.lowerBound] == Self.making)
    }

    private static let making = """
        private let subscribe: ReportLibrary.Opener
        private let pause: @Sendable () async -> Void
        private let reads: OffPoolReader
        private var latest = LatestCapabilities()
        private var requests: SourceRequests?
        private var subscription: EnergySubscription?
        private var baseline: (report: EnergyReport, age: Duration)?
        private var whole: [PowerComponent: Int] = [:]
        private var moving: Set<PowerComponent> = []
        private var readsSinceRequest = readsBetweenRequests
        private var beginnings = 0
        public init() {
            self.init(
                subscribe: { group, isWanted throws(ReportFailure) in
                    try ReportLibrary.subscribe(to: group, where: isWanted)
                },
                pause: { try? await Task.sleep(for: .milliseconds(250)) }
            )
        }
        init(
            subscribe: @escaping ReportLibrary.Opener,
            pause: @escaping @Sendable () async -> Void = {},
            reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.component-power")
        ) {
            self.subscribe = subscribe
            self.pause = pause
            self.reads = reads
        }

    """

    // MARK: - Someone looks

    /// Someone looks 100.5 s into the run. The sampler reads at the next whole second and then in the source's slots,
    /// so the second read comes four seconds after the first: too soon for a figure. The first one is for nine seconds.
    @Test func `it looks when first watched, reads every five seconds, and lets go ten seconds after`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        let reader = OffPoolReader(label: "test")
        var run = await SamplerRun.start([ComponentPowerSource(subscribe: reports.subscribe, reads: reader)])
        await run.clock.waitForSleepers(until: [3600])
        await Self.settled(run)
        run.clock.advance(to: 100.5)
        #expect(reports.asked.isNothing)

        await run.sampler.setAttention(Self.watched)
        #expect(await run.next(1) == [.capabilitiesChanged(Self.id, Source.every)])
        let overNine: MetricReadings = [
            Source.cpu: .known(100.0 / 9), Source.neural: .known(10.0 / 9), Source.memory: .known(20.0 / 9),
        ]
        for (second, readings) in [
            (101.0, Source.allUnknown), (105, Source.allUnknown), (110, overNine), (115, Source.readings),
        ] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second, readings)])
        }
        #expect(reports.asked.subscriptions.count == 1)
        #expect(reports.asked.reports == 6)

        await run.clock.waitForSleepers(until: [120])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 120)
        await run.clock.waitForSleepers(until: [125])
        await reader.drained()
        #expect(reports.held == 1)
        run.clock.advance(to: 125)
        await reports.untilHeld(0)
        await run.clock.waitForSleepers(until: [3725])
        await Self.settled(run)
        #expect(reports.asked.reports == 6)

        // Someone looks again, in a slot's own second.
        run.clock.advance(to: 199.5)
        await run.sampler.setAttention(Self.watched)
        for (second, readings) in [(200.0, Source.allUnknown), (205, Source.readings)] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second, readings)])
        }
        #expect(reports.asked.subscriptions.count == 2)
        await run.stop()
        await reader.drained()
        #expect(reports.held == 0)
    }

    /// README.md rule 18: nothing a read from before the source let go says, however late, undoes the answer to the new
    /// request.
    @Test func `watched again while a read from before is stuck, it is read at its next turn, not a minute later`(
    ) async {
        let reports = ScriptedReports(PowerFixtures.all)
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let source = ComponentPowerSource(subscribe: reports.subscribe, reads: reader)
        var run = await SamplerRun.start([source], watched: [Self.id])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [5])
        reports.hold(on: stuck)
        run.clock.advance(to: 5)
        await stuck.untilStarted()
        reports.hold(on: nil)

        // The watching stops, and the source lets go while that read is still under way.
        await run.clock.waitForSleepers(until: [10])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 10)
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: 15)
        await run.clock.waitForSleepers(until: [20])

        // Someone looks again, and only then does the read end. Its subscription goes with it.
        run.clock.advance(to: 16.5)
        await run.sampler.setAttention(Self.watched)
        while !Task.isCancelled, reader.waitingCallers == 0 {
            await Task.yield()
        }
        stuck.release()
        #expect(await run.next(1) == [.missed(Self.id, VitalsSamplerTests.gap(run.clock, 5, 10, .sourceFailed))])
        while !Task.isCancelled, await !run.sampler.capabilityAsks.hasEnded(2, to: Self.id) {
            await Task.yield()
        }
        // Had that read voided the answer, the source would now be unavailable, and next asked at 60 seconds.
        #expect(await run.sampler.capabilities(of: Self.id) == Source.every)
        await reports.untilHeld(1)
        let overEight: MetricReadings = [
            Source.cpu: .known(100.0 / 8), Source.neural: .known(10.0 / 8), Source.memory: .known(20.0 / 8),
        ]
        for (second, readings) in [(17.0, Source.allUnknown), (20, Source.allUnknown), (25, overEight)] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second, readings)])
        }
        await run.stop()
    }

    @Test func `counters that go are a gap, and are found again within a minute, without a restart`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        var run = await SamplerRun.start([ComponentPowerSource(subscribe: reports.subscribe)], watched: [Self.id])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [5])
        reports.refuse(.refused)
        reports.setMakesReports(false)
        run.clock.advance(to: 5)
        await run.untilFailed(Self.id, at: 5)
        // Asked again at once, the source looks three times beside the one at launch, and finds nothing.
        while !Task.isCancelled, await !run.sampler.capabilityAsks.hasEnded(2, to: Self.id) {
            await Task.yield()
        }
        #expect(reports.asked.groups.count == 1 + ComponentPowerSource.attempts)
        #expect(await run.sampler.capabilities(of: Self.id) == Source.every)

        reports.refuse(nil)
        reports.setMakesReports(true)
        // The sampler looks once more, a second later, for what sources ask of it.
        await run.clock.waitForSleepers(until: [6])
        run.clock.advance(to: 6)
        for second in stride(from: 10.0, through: 60, by: 5) {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            let gap = VitalsSamplerTests.gap(run.clock, second - 5, second, .sourceFailed)
            #expect(await run.next(1) == [.missed(Self.id, gap)])
            if second < 60 {
                await run.untilFailed(Self.id, at: second)
            }
        }
        // The read at the minute itself can come before the answer or after it.
        while !Task.isCancelled, await !run.sampler.capabilityAsks.hasEnded(3, to: Self.id) {
            await Task.yield()
        }
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: Self.id) != nil {
            await Task.yield()
        }
        run.clock.advance(to: 65)
        _ = await run.next(2)
        run.clock.advance(to: 70)
        #expect(await run.next(1) == [Self.sampled(run, at: 70)])
        await run.stop()
    }
}
