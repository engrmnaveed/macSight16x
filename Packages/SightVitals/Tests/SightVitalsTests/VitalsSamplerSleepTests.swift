// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerSleepTests {
    typealias HeldSource = VitalsSamplerDeadlineTests.HeldSource
    typealias Sampler = VitalsSamplerTests

    @Test(arguments: [false, true], [4.0, 30.0])
    func `an interrupted read leaves no value or continuous rate`(timerFirst: Bool, sleep: Double) async {
        let source = HeldSource()
        var run = await SamplerRun.start([source], watched: ["held"])
        let (clock, sampler) = (run.clock, run.sampler)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        await source.untilHeld()
        await clock.waitForSleepers(until: [2])
        let wake = 1 + sleep
        clock.advance(to: wake, waking: timerFirst, asleep: true)
        if timerFirst {
            await clock.waitForSleepers(until: [wake + 1])
            #expect(await !sampler.isOverdue(.read("held")))
        }
        await source.release()
        while !Task.isCancelled, await sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        #expect(await sampler.latestSample(of: "held")?.time == clock.date(0))
        clock.advance(to: wake)
        await clock.waitForSleepers(until: [wake + 1])
        #expect(await sampler.gaps(of: "held", since: .distantPast) == [
            Sampler.gap(clock, 1, wake, .notRunning),
        ])
        clock.advance(to: wake + 1)
        while !Task.isCancelled, await source.contexts.last?.time != clock.date(wake + 1) {
            await Task.yield()
        }
        #expect(await source.contexts.last?.isContinuous == false)
        await run.stop()
    }

    @Test(arguments: [false, true], [1, 2])
    func `preemption inside the clock bracket cannot hide sleep`(sleep: Bool, pauses: Int) async {
        let source = HeldSource(hold: 1, table: VitalsSamplerFactsLossTests.minutely)
        let run = await SamplerRun.start([source])
        let (clock, sampler) = (run.clock, run.sampler)
        await source.untilHeld()
        await clock.waitForSleepers(until: [15])
        clock.advance(to: 15, waking: false)
        clock.advance(to: 19, waking: false, asleep: sleep)
        clock.pauseBetweenClocks(pauses)
        await source.release()
        while !Task.isCancelled, await sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        let gaps = await sampler.gaps(of: "held", since: .distantPast)
        #expect(gaps.first?.reason == (sleep || pauses > 1 ? .notRunning : .sourceFailed))
        #expect(await sampler.latestSample(of: "held") == nil)
        await run.stop()
    }

    @Test(arguments: [false, true])
    func `a new watch starts without an earlier sleep`(watchedBefore: Bool) async {
        let source = VitalsSamplerRestingTests.source()
        var run = await SamplerRun.start([source], watched: watchedBefore ? [source.id] : [])
        let (clock, sampler) = (run.clock, run.sampler)
        if watchedBefore {
            _ = await run.next(2)
        }
        await clock.waitForSleepers(until: [watchedBefore ? 2 : 3600])
        clock.advance(to: 60, waking: false, asleep: true)
        await sampler.setAttention(.background)
        clock.advance(to: 118, waking: false)
        await sampler.eraseHistory()
        await source.setFailsReads(true)
        clock.advance(to: 120, waking: false)
        await sampler.setAttention(VitalsAttention(watched: [source.id]))
        for index in 0 ... 3 {
            if index == 3 {
                await source.setFailsReads(false)
            }
            clock.advance(to: 120 + Double(index * 2))
            await VitalsSamplerLettingGoTests.until(source, reads: index + (watchedBefore ? 2 : 1))
            while !Task.isCancelled, await sampler.schedule.continuity(of: source.id) != nil {
                await Task.yield()
            }
        }
        #expect(await sampler.gaps(of: source.id, since: .distantPast) == [
            Sampler.gap(clock, 120, 126, .sourceFailed),
        ])
        await run.stop()
    }

    @Test func `a held read keeps the sleep with the watch that saw it`() async {
        let source = HeldSource(hold: 1, table: VitalsSamplerRestingTests.table)
        let run = await SamplerRun.start([source], watched: [source.id])
        let (clock, sampler) = (run.clock, run.sampler)
        await source.untilHeld()
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 4, waking: false, asleep: true)
        await sampler.setAttention(.background)
        clock.advance(to: 8, waking: false)
        await sampler.setAttention(VitalsAttention(watched: [source.id]))
        clock.advance(to: 8)
        await clock.waitForSleepers(until: [10])
        clock.advance(to: 19)
        await clock.waitForSleepers(until: [20])
        await source.release()
        while !Task.isCancelled, await sampler.schedule.continuity(of: source.id) != nil {
            await Task.yield()
        }
        #expect(await sampler.gaps(of: source.id, since: .distantPast) == [
            Sampler.gap(clock, 0, 6, .notRunning),
            Sampler.gap(clock, 8, 19, .sourceFailed),
        ])
        await run.stop()
    }

    enum Pause: CaseIterable {
        case betweenClocks, delayedObservation, minute, fractional, watch
    }

    @Test(arguments: [false, true], Pause.allCases)
    func `only observed waking time can be a failure`(timerFirst: Bool, pause: Pause) async {
        let table = pause == .minute ? VitalsSamplerFactsLossTests.minutely : StandIn.coverage()
        let source = HeldSource(hold: 1, table: table)
        let run = await SamplerRun.start([source], watched: pause == .watch ? [] : ["held"])
        let (clock, sampler) = (run.clock, run.sampler)
        await source.untilHeld()
        await clock.waitForSleepers(until: [pause == .minute ? 15 : pause == .watch ? 5 : 1])
        let (end, expected) = await pauseClock(run, for: pause, timerFirst: timerFirst)
        if timerFirst {
            let next = pause == .minute ? 120 : end.rounded(.down) + 1
            await clock.waitForSleepers(until: [next])
        }
        await source.release()
        while !Task.isCancelled, await sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        clock.advance(to: end)
        let actual = await sampler.gaps(of: "held", since: .distantPast)
        #expect(actual == expected)
        #expect(await sampler.latestSample(of: "held") == nil)
        await run.stop()
    }

    private func pauseClock(_ run: SamplerRun, for pause: Pause, timerFirst: Bool) async -> (Double, [ObservationGap]) {
        let (clock, sampler) = (run.clock, run.sampler)
        var expected: [ObservationGap] = []
        let end: Double
        switch pause {
        case .betweenClocks:
            clock.sleepBetweenClockReads()
            clock.advance(to: 1, waking: timerFirst)
            end = 61
        case .delayedObservation:
            clock.advance(to: 3, waking: false)
            clock.advance(to: 63, waking: false, asleep: true)
            if timerFirst {
                clock.advance(to: 65)
                await clock.waitForSleepers(until: [66])
            }
            end = 75
            clock.advance(to: end, waking: timerFirst)
        case .minute, .fractional:
            clock.advance(to: 15)
            await clock.waitForSleepers(until: [pause == .minute ? 60 : 16])
            expected = [Sampler.gap(clock, 0, 15, .sourceFailed)]
            #expect(await sampler.gaps(of: "held", since: .distantPast) == expected)
            clock.advance(to: pause == .minute ? 20 : 15.25, waking: false)
            end = pause == .minute ? 80 : 75.25
            clock.advance(to: end, waking: timerFirst, asleep: true)
        case .watch:
            end = 60
            clock.advance(to: end, waking: false, asleep: true)
            await sampler.setAttention(VitalsAttention(watched: ["held"]))
            if timerFirst {
                clock.advance(to: end)
            }
        }
        expected.append(Sampler.gap(clock, expected.isEmpty ? 0 : 15, end, .notRunning))
        return (end, expected)
    }

    @Test(arguments: [44.999, 45.0])
    func `a request counts only waking time`(answer: Double) async {
        let source = TableSource("held")
        await source.setAsksHeld(from: 1)
        let run = await SamplerRun.start([source])
        await VitalsSamplerAskingTests.until(source, askedTimes: 1)
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: 30, waking: false, asleep: true)
        run.clock.advance(to: answer, waking: false)
        await source.releaseAsks(butHoldFrom: 2)
        while !Task.isCancelled, await run.sampler.appliedAsk["held"] == nil,
              await !run.sampler.timedOutAsks.contains("held")
        {
            await Task.yield()
        }
        #expect(await (run.sampler.capabilities(of: "held") != nil) == (answer < 45))
        await source.releaseAsks()
        await run.stop()
    }

    @Test func `two sleeps within one read count toward neither its deadline nor its failure`() async {
        let source = HeldSource(hold: 1)
        let run = await SamplerRun.start([source], watched: ["held"])
        let (clock, sampler) = (run.clock, run.sampler)
        await source.untilHeld()
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 4, asleep: true)
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 7, waking: false)
        clock.advance(to: 27, asleep: true)
        await clock.waitForSleepers(until: [28])
        clock.advance(to: 38)
        await clock.waitForSleepers(until: [39])
        #expect(await !sampler.isOverdue(.read("held")))
        clock.advance(to: 39)
        await clock.waitForSleepers(until: [40])
        #expect(await sampler.isOverdue(.read("held")))
        #expect(await sampler.gaps(of: "held", since: .distantPast) == [
            Sampler.gap(clock, 0, 39, .notRunning),
        ])
        await source.release()
        await run.stop()
    }
}
