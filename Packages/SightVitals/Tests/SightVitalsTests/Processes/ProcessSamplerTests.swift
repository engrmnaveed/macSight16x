// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The sampler's schedule on a clock the test moves: every 10 s while nobody looks, every 2 s while someone does, and
/// rates only between two passes with nothing between them.
@Suite(.timeLimit(.minutes(10)))
struct ProcessSamplerTests {
    /// Every 2 s while watched and every 10 s otherwise, so the schedule is easy to follow.
    static let rule = SamplingRule(whileWatched: .seconds(2), otherwise: .seconds(10))

    private func cpu(_ sampler: ProcessSampler<ManualClock>) async -> Observed<Double>? {
        await sampler.latest()?.processes.first?.cpu
    }

    private func start(_ reader: ScriptedProcessReader, clock: ManualClock) -> (ProcessSampler<ManualClock>, Task<
        Void,
        Never
    >) {
        let sampler = ProcessSampler(reader: reader, clock: clock, rule: Self.rule)
        return (sampler, Task { await sampler.run() })
    }

    @Test func `the first pass has no rates and the next one, an interval later, has them`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let (sampler, task) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        #expect(reader.reads == 1)
        #expect(await cpu(sampler) == .unknown(.notReported))
        #expect(await sampler.latest()?.time == clock.date(0))

        clock.advance(to: 10)
        await clock.waitForSleepers(until: [20])
        #expect(reader.reads == 2)
        #expect(await cpu(sampler) == .known(0.1))
        task.cancel()
        await task.value
    }

    @Test func `looking at a list reads at once and then every 2 s, and the rates carry over`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let (sampler, task) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        clock.advance(to: 5)
        await sampler.setWatched(true)
        await clock.waitForSleepers(until: [7])
        #expect(reader.reads == 2)
        #expect(await cpu(sampler) == .known(0.2)) // one second of CPU over the 5 s since the background pass

        clock.advance(to: 7)
        await clock.waitForSleepers(until: [9])
        #expect(await cpu(sampler) == .known(0.5))

        await sampler.setWatched(false)
        await clock.waitForSleepers(until: [17])
        #expect(reader.reads == 3)
        task.cancel()
        await task.value
    }

    @Test func `a pass long after the one before, as after sleep, has no rates`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let (sampler, task) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        clock.advance(to: 16)
        await clock.waitForSleepers(until: [26])
        #expect(await cpu(sampler) == .unknown(.notReported))
        clock.advance(to: 26)
        await clock.waitForSleepers(until: [36])
        #expect(await cpu(sampler) == .known(0.1))
        task.cancel()
        await task.value
    }

    @Test func `a failed pass publishes nothing and the pass after it has no rates`() async {
        let clock = ManualClock()
        let pass = { (seconds: Double) in ProcessFixtures.pass([ProcessFixtures.counters(10, cpuSeconds: seconds)]) }
        let reader = ScriptedProcessReader([
            .success(pass(0)),
            .failure(.readFailed),
            .success(pass(2)),
            .success(pass(3)),
        ], clock: clock)
        let (sampler, task) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        clock.advance(to: 10)
        await clock.waitForSleepers(until: [20])
        #expect(await sampler.latest()?.time == clock.date(0))
        clock.advance(to: 20)
        await clock.waitForSleepers(until: [30])
        #expect(await cpu(sampler) == .unknown(.notReported))
        clock.advance(to: 30)
        await clock.waitForSleepers(until: [40])
        #expect(await cpu(sampler) == .known(0.1))
        task.cancel()
        await task.value
    }

    @Test func `a stream starts with the newest snapshot and then gives each new one`() async {
        let clock = ManualClock()
        let (sampler, task) = start(ScriptedProcessReader.steady(clock: clock), clock: clock)
        await clock.waitForSleepers(until: [10])
        var updates = await sampler.updates().makeAsyncIterator()
        #expect(await updates.next()?.time == clock.date(0))
        clock.advance(to: 10)
        #expect(await updates.next()?.time == clock.date(10))
        task.cancel()
        await task.value
    }

    @Test func `a new run starts a new history`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let (sampler, first) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        first.cancel()
        await first.value
        clock.advance(to: 10)
        let second = Task { await sampler.run() }
        await clock.waitForSleepers(until: [20])
        #expect(reader.reads == 2)
        #expect(await cpu(sampler) == .unknown(.notReported))
        second.cancel()
        await second.value
    }

    /// No screen that lists processes is open when the person erases what Sight has stored, so nothing would take the
    /// place of the list of programs read the last time one was.
    @Test func `told to forget, a sampler that does not run holds no pass`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let (sampler, task) = start(reader, clock: clock)
        await clock.waitForSleepers(until: [10])
        task.cancel()
        await task.value
        #expect(await sampler.latest() != nil)
        await sampler.forget()
        #expect(await sampler.latest() == nil)
        #expect(await !sampler.holdsAPass)
        #expect(reader.timesForgotten == 1)
    }

    /// Told while a list can be open: the next pass comes when it would have, with its rates.
    @Test func `told to forget, a sampler that runs goes on with the pass after`() async {
        let clock = ManualClock()
        let (sampler, task) = start(ScriptedProcessReader.steady(clock: clock), clock: clock)
        await clock.waitForSleepers(until: [10])
        await sampler.forget()
        #expect(await sampler.latest() == nil)
        clock.advance(to: 10)
        await clock.waitForSleepers(until: [20])
        #expect(await cpu(sampler) == .known(0.1))
        task.cancel()
        await task.value
    }

    @Test func `a rule that does not read while nobody looks waits for someone to look`() async {
        let clock = ManualClock()
        let reader = ScriptedProcessReader.steady(clock: clock)
        let sampler = ProcessSampler(
            reader: reader,
            clock: clock,
            rule: SamplingRule(whileWatched: .seconds(2), otherwise: nil)
        )
        let task = Task { await sampler.run() }
        await clock.waitForSleepers(until: [3600])
        #expect(reader.reads == 0)
        await sampler.setWatched(true)
        await clock.waitForSleepers(until: [2])
        #expect(reader.reads == 1)
        task.cancel()
        await task.value
    }
}
