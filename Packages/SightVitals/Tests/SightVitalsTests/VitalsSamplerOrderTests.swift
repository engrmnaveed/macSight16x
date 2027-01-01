// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerOrderTests {
    typealias Sampler = VitalsSamplerTests
    static let minute = VitalsSamplerFactsLossTests.minutely

    @Test func `the order of sleep, erase, restart and the timer cannot save a stale answer`() async {
        var random = SeededRandom(seed: 17_032_027)
        for trial in 0 ..< 200 {
            let awake = Double(random.next(upTo: 24) + 1)
            let before = Double(random.next(upTo: UInt64(awake)))
            let sleep = random.next(upTo: 2) == 0 ? 0 : Double(random.next(upTo: 30) + 1)
            let erase = random.next(upTo: 3) == 0
            let restart = random.next(upTo: 2) == 0
            let timerFirst = random.next(upTo: 2) == 0
            let end = awake + sleep
            let source = VitalsSamplerDeadlineTests.HeldSource(hold: 1, table: Self.minute)
            let run = await SamplerRun.start([source])
            let (clock, sampler) = (run.clock, run.sampler)
            await source.untilHeld()
            await clock.waitForSleepers(until: [15])
            clock.advance(to: before, waking: false)
            clock.advance(to: before + sleep, waking: false, asleep: true)
            if erase {
                await sampler.eraseHistory()
            }
            clock.advance(to: end, waking: timerFirst)
            if timerFirst, end >= 15 {
                while !Task.isCancelled, await sampler.observed < .seconds(end) {
                    await Task.yield()
                }
                #expect(await sampler.isOverdue(.read(source.id)) == (awake >= 15), "Order \(trial)")
            }
            await finish(run, held: source, restarting: restart)
            let expired = awake >= 15 || sleep > 0
            // Stopping can also discard a capabilities refresh. Check the original sample separately.
            let points = await sampler.points(of: StandIn.metric, since: .distantPast)
            #expect(points.contains { $0.time == clock.date(0) } == !(expired || erase), "Order \(trial)")
            if expired || erase {
                #expect(await source.discards >= 1, "Order \(trial)")
            }
            if expired {
                let reason: GapReason = sleep > 0 ? .notRunning : .sourceFailed
                let expected = Sampler.gap(clock, erase ? before + sleep : 0, end, reason)
                #expect(await sampler.gaps(of: source.id, since: .distantPast) == [expected], "Order \(trial)")
            }
        }
    }

    private func finish(_ run: SamplerRun, held source: VitalsSamplerDeadlineTests.HeldSource, restarting: Bool) async {
        var run = run
        let original = run.task
        if restarting {
            run.restartAtOnce()
            while !Task.isCancelled, await run.sampler.requestLine != nil {
                await Task.yield()
            }
        }
        await source.release()
        if restarting {
            await original.value
        } else {
            while !Task.isCancelled, await run.sampler.schedule.continuity(of: source.id) != nil {
                await Task.yield()
            }
        }
        await run.stop()
    }

    @Test func `sleep after a completed failure is never part of that failure`() async throws {
        var random = SeededRandom(seed: 17_032_027)
        for trial in 0 ..< 200 {
            let before = trial == 0 ? 20 : Double(random.next(upTo: 59) + 1)
            let wake = trial == 0 ? 80 : Double(random.next(upTo: 59) + 60)
            let source = TableSource("disk", table: Self.minute)
            await source.setFailsReads(true)
            let run = await SamplerRun.start([source])
            let (clock, sampler) = (run.clock, run.sampler)
            await VitalsSamplerLettingGoTests.until(source, reads: 1)
            await clock.waitForSleepers(until: [60])
            let early = await sampler.gaps(of: source.id, since: .distantPast)
            await source.setFailsReads(false)
            clock.advance(to: before, waking: false)
            clock.advance(to: wake, asleep: true)
            await VitalsSamplerLettingGoTests.until(source, reads: 2)
            await run.stop()
            try #require(early.isEmpty, "Order \(trial)")
            #expect(await sampler.gaps(of: source.id, since: .distantPast) == [
                Sampler.gap(clock, 0, wake, .notRunning),
            ], "Order \(trial)")
        }
    }
}
