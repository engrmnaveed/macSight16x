// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The facts reads a source is owed at the whole minutes of the run because its last facts read did not work: owed
/// only while the source is available, counted once a read has ended, and never carried over a loss of the source.
/// Time is the test's clock; reads of facts are held with gates, never with real time.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerFactsOwedTests {
    typealias Facts = VitalsSamplerFactsTests
    typealias Loss = VitalsSamplerFactsLossTests

    /// The stand-in's table on a rule that reads it every five seconds while watched and not at all otherwise: when
    /// nobody watches it, nothing but what it is owed wakes the sampler.
    static let onlyWhileWatched = StandIn.coverage(SamplingRule(whileWatched: .seconds(5), otherwise: nil))

    /// Lets the next whole minute pass while a facts read that works is held, then lets the read end and one more
    /// minute pass. Nothing is owed: no read is remembered to follow the held one at the minute, and none starts
    /// after it.
    static func expectNothingOwed(in run: SamplerRun, from source: TableSource, atMinute minute: Double) async {
        let (clock, sampler) = (run.clock, run.sampler)
        let asks = await sampler.factAskCount
        await clock.waitForSleepers(until: [minute])
        clock.advance(to: minute)
        await clock.waitForSleepers(until: [minute + 60])
        #expect(await !sampler.factAsks.isRemembered("facts"))
        await source.setFactsHeld(false)
        await source.releaseFacts()
        await Facts.until(sampler, gives: .known(Facts.one))
        await clock.waitForSleepers(until: [minute + 60])
        clock.advance(to: minute + 60)
        await clock.waitForSleepers(until: [minute + 120])
        #expect(await sampler.factAskCount == asks)
    }

    @Test func `a source owed its facts wakes the sampler at the minute, when nothing else is due then`() async {
        let clock = ManualClock()
        let source = TableSource("facts", table: Self.onlyWhileWatched, clock: clock)
        await source.set(facts: Facts.one)
        await source.setFailsFacts(true)
        let run = await SamplerRun.start([source], clock: clock)
        await Facts.until(source, factReads: 1)
        await Facts.untilAnswered(run.sampler)

        // The source is not read and no request is due: the sampler wakes at the minute for its facts alone.
        await source.setFailsFacts(false)
        await clock.waitForSleepers(until: [60])
        clock.advance(to: 60)
        await Facts.until(run.sampler, gives: .known(Facts.one))
        #expect(await source.factReads == 2)
        #expect(await source.reads == 0)
        await run.stop()
    }

    @Test func `a new run owes no facts for a read that failed in the run before`() async {
        let clock = ManualClock()
        let source = TableSource("facts", table: Loss.minutely, clock: clock)
        await source.set(facts: Facts.one)
        await source.setFailsFacts(true)
        var run = await SamplerRun.start([source], clock: clock)
        await Facts.until(source, factReads: 1)
        await Facts.untilAnswered(run.sampler)
        await run.stop()

        // The next run's first facts read works, and is held past the minute: none is owed meanwhile.
        await source.setFailsFacts(false)
        await source.setFactsHeld(true)
        run.start()
        await Facts.until(source, factReads: 2)
        await Self.expectNothingOwed(in: run, from: source, atMinute: 60)
        #expect(await source.factReads == 2)
        await run.stop()
    }

    @Test func `a source lost after a failed facts read owes none once it is back, while its first read runs`(
    ) async {
        let clock = ManualClock()
        let source = TableSource("facts", table: Loss.minutely, clock: clock)
        await source.set(facts: Facts.one)
        await source.setFailsFacts(true)
        let run = await SamplerRun.start([source], clock: clock)
        let sampler = run.sampler
        await Facts.until(source, factReads: 1)
        await Facts.untilAnswered(sampler)

        // Lost at one second: the failed read is forgotten, and nothing is owed while the source is unavailable.
        await source.set(table: .unavailable(.interfaceMissing))
        let lost = BackgroundCall { await sampler.refreshCapabilities(of: "facts") }
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        await lost.wait()

        // Back at two seconds, and read at the next. Its facts are read again, and that read, which works, is held
        // past the minute: it is the read that counts once it has ended, so none is owed meanwhile.
        await source.set(table: Loss.minutely)
        await source.setFailsFacts(false)
        await source.setFactsHeld(true)
        let back = BackgroundCall { await sampler.refreshCapabilities(of: "facts") }
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        await back.wait()
        await Facts.until(source, factReads: 2)
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        await Self.expectNothingOwed(in: run, from: source, atMinute: 60)
        #expect(await source.factReads == 2)
        await run.stop()
    }
}
