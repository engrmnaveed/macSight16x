// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// How long the fan source keeps its connection to the controller: for as long as a run lasts, watched or not, and no
/// longer. Time is the test's clock, and the controller is made up.
@Suite(.timeLimit(.minutes(10)))
struct FanConnectionTests {
    static let id = FanMetric.source

    static func sampled(_ run: SamplerRun, at seconds: Double) -> VitalsUpdate {
        .sampled(MetricSample(source: id, time: run.clock.date(seconds), readings: FanSourceTests.readings))
    }

    @Test func `with nobody looking the fans are read every five seconds, over one connection for each run`() async {
        let controller = ScriptedController(FanFixtures.turning)
        var run = await SamplerRun.start([FanSource(open: controller.open)])
        #expect(await run.next(2) == [.capabilitiesChanged(Self.id, FanSourceTests.covered), Self.sampled(run, at: 0)])
        for second in [5.0, 10, 15] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [Self.sampled(run, at: second)])
        }
        await controller.untilOpen(1)
        #expect(controller.asked.classes.count == 1)

        // Sight stops reading, and starts again.
        await run.stop()
        await controller.untilOpen(0)
        run.start()
        #expect(await run.next(1) == [Self.sampled(run, at: 15)])
        await controller.untilOpen(1)
        #expect(controller.asked.classes.count == 2)
        await run.stop()
        await controller.untilOpen(0)
    }

    @Test func `a discarded fan refresh gets one new count before the next sample`() async {
        let clock = ManualClock()
        let controller = ScriptedController(FanFixtures.turning)
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let open: SMCConnection.Opener = { name throws(SMCFailure) in
            let send = try controller.open(name)
            return { block throws(SMCFailure) in
                if clock.now.offset == .seconds(1) {
                    stuck.block()
                }
                return try send(block)
            }
        }
        var run = await SamplerRun.start([FanSource(open: open, reads: reader)], clock: clock)
        let sampler = run.sampler
        _ = await run.next(2)
        while !Task.isCancelled, await !sampler.factAsks.hasEnded(1, to: Self.id) {
            await Task.yield()
        }
        clock.advance(to: 1)
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: Self.id) }
        await stuck.untilStarted()
        reader.expireCurrentRead()
        for slot in [5.0, 10, 15] {
            clock.advance(to: slot)
            await run.untilFailed(Self.id, at: slot)
        }
        await clock.waitForSleepers(until: [16])
        clock.advance(to: 16.001, waking: false)
        stuck.release()
        await refresh.wait()
        clock.advance(to: 17)
        await clock.waitForSleepers(until: [20])
        await VitalsSamplerLettingGoTests.untilAnswered(sampler, of: Self.id)
        clock.advance(to: 20)
        await clock.waitForSleepers(until: [25])
        while !Task.isCancelled, await sampler.schedule.continuity(of: Self.id) != nil {
            await Task.yield()
        }
        #expect(await sampler.latestSample(of: Self.id)?.time == clock.date(20))
        #expect(controller.asked.keys(FanSourceTests.value).filter { $0 == "FNum" }.count == 3)
        await run.stop()
    }

    @Test func `a connection opened by a look that ends after the source let go is closed`() async {
        let controller = ScriptedController(FanFixtures.turning)
        let stuck = StuckRead()
        let open: SMCConnection.Opener = { name throws(SMCFailure) in
            stuck.block()
            return try controller.open(name)
        }
        let reader = OffPoolReader(label: "test")
        let source = FanSource(open: open, reads: reader)
        let request = BackgroundCall { _ = await source.capabilities() }
        await stuck.untilStarted()
        await source.letGo()
        stuck.release()
        await request.wait()
        await reader.drained()
        #expect(controller.asked.classes.count == 1)
        await controller.untilOpen(0)
    }

    @Test func `a connection in use when the source let go is closed once the read has ended`() async throws {
        let controller = ScriptedController(FanFixtures.turning)
        let stuck = StuckRead()
        let isStuck = Mutex(false)
        let open: SMCConnection.Opener = { name throws(SMCFailure) in
            let send = try controller.open(name)
            return { block throws(SMCFailure) in
                if isStuck.withLock({ $0 }) {
                    stuck.block()
                }
                return try send(block)
            }
        }
        let reader = OffPoolReader(label: "test")
        let source = FanSource(open: open, reads: reader)
        #expect(await source.capabilities() == FanSourceTests.covered)
        await controller.untilOpen(1)

        isStuck.withLock { $0 = true }
        let read = BackgroundCall { _ = try? await FanSourceTests.sample(source) }
        await stuck.untilStarted()
        isStuck.withLock { $0 = false }
        await source.letGo()
        stuck.release()
        await read.wait()
        await reader.drained()
        await controller.untilOpen(0)

        // Read again, it opens another.
        #expect(try await FanSourceTests.sample(source) == FanSourceTests.readings)
        await controller.untilOpen(1)
    }
}
