// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// Facts reads that do not work, or that end too late: a read that fails, one that ends after its source became
/// unavailable or after the run was stopped, and the facts of a source that is not read. Time is the test's clock;
/// reads of facts are held with gates, never with real time.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerFactsLossTests {
    typealias Facts = VitalsSamplerFactsTests

    /// The stand-in's table on a rule that reads it once a minute, so the sampler wakes only on the whole minutes.
    static let minutely = StandIn.coverage(SamplingRule(whileWatched: .seconds(60), otherwise: .seconds(60)))

    @Test func `a facts read that fails leaves the facts the run has`() async {
        let (source, run) = await Facts.started()
        await source.setFailsFacts(true)
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await refresh.wait()
        #expect(refresh.hasReturned)
        #expect(await source.factReads == 2)
        #expect(await run.sampler.facts(StandInFacts.self) == .known(Facts.one))
        await run.stop()
    }

    @Test func `a source whose facts read failed has them read again at the minute, until a read works`(
    ) async throws {
        let clock = ManualClock()
        let source = TableSource("facts", table: Self.minutely, clock: clock)
        await source.set(facts: Facts.one)
        await source.setFailsFacts(true)
        let run = await SamplerRun.start([source], clock: clock)
        let sampler = run.sampler
        await Facts.until(source, factReads: 1)
        await Facts.untilAnswered(sampler)
        #expect(await sampler.facts(StandInFacts.self) == .unknown(.notReported))

        // Read again at the minute. That read is held past the next minute: the read owed then is remembered to
        // follow it, and none starts beside it.
        await source.setFactsHeld(true)
        await clock.waitForSleepers(until: [60])
        clock.advance(to: 60)
        await clock.waitForSleepers(until: [120])
        try #require(await sampler.factAskCount == 2)
        clock.advance(to: 120)
        await clock.waitForSleepers(until: [180])
        #expect(await sampler.factAskCount == 2)
        #expect(await sampler.factAsks.isRemembered("facts"))

        // The held read fails; the one that follows it works, and the facts are read no more.
        await source.setFactsHeld(false)
        await source.setFailsFacts(false)
        await source.releaseFacts()
        await Facts.until(sampler, gives: .known(Facts.one))
        #expect(await sampler.factAskCount == 3)
        await clock.waitForSleepers(until: [180])
        clock.advance(to: 180)
        await clock.waitForSleepers(until: [240])
        #expect(await sampler.factAskCount == 3)
        #expect(await source.factReads == 3)
        #expect(await source.mostFactReadsUnderWay == 1)
        await run.stop()
    }

    @Test func `facts read for a source that became unavailable meanwhile are dropped, and its facts forgotten`(
    ) async {
        let (source, started) = await Facts.started()
        var run = started
        let sampler = run.sampler
        // The next facts read says two, but only once the source has become unavailable.
        await source.set(facts: Facts.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await Facts.until(source, factReads: 2)
        // The read at one second runs beside the facts read, and is let to end before the source becomes
        // unavailable: a sample that ended after would be dropped.
        #expect(await run.next(1, includingFacts: true) == [run.sampled("facts", at: 1, value: 1)])
        await source.set(table: .unavailable(.interfaceMissing))
        await run.sampler.refreshCapabilities(of: "facts")
        // The table that says the source is unavailable, then its facts forgotten.
        #expect(await run.next(2, includingFacts: true) == [
            .capabilitiesChanged("facts", .unavailable(.interfaceMissing)),
            .factsChanged("facts"),
        ])
        #expect(await run.sampler.facts(StandInFacts.self) == .unknown(.notCovered))
        await source.releaseFacts()
        await refresh.wait()
        #expect(await run.sampler.factValues["facts"] == nil)
        await run.stop()
    }

    @Test func `a facts read held while the source was unavailable and came back is not applied`() async {
        let (source, run) = await Facts.started()
        let (clock, sampler) = (run.clock, run.sampler)
        // The next facts read says two, and is held until the source has been unavailable and is back.
        await source.set(facts: Facts.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        clock.advance(to: 1)
        await Facts.until(source, factReads: 2)
        await source.set(table: .unavailable(.interfaceMissing))
        await sampler.refreshCapabilities(of: "facts")
        #expect(await sampler.facts(StandInFacts.self) == .unknown(.notCovered))

        // Back at the next second, with other facts: they are read once the held read has ended.
        await source.set(facts: Facts.three)
        await source.set(table: StandIn.coverage())
        let back = BackgroundCall { await sampler.refreshCapabilities(of: "facts") }
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        await back.wait()
        #expect(await sampler.factAsks.isRemembered("facts"))

        // The held read ends with what the source told before it was lost, which is not applied. The read that follows
        // it is held too, so the facts can be looked at between the two.
        await source.releaseFacts()
        await Facts.until(source, factReads: 3)
        #expect(await sampler.facts(StandInFacts.self) == .unknown(.notReported))
        await refresh.wait()
        await source.setFactsHeld(false)
        await source.releaseFacts()
        await Facts.until(sampler, gives: .known(Facts.three))
        await run.stop()
    }

    @Test func `the facts of a source that is not read are not read, and a refresh of them returns`() async throws {
        let clock = ManualClock()
        let source = TableSource("facts", table: .unavailable(.hardwareAbsent), clock: clock)
        await source.set(facts: Facts.one)
        var run = await SamplerRun.start([source], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged("facts", .unavailable(.hardwareAbsent))])
        try #require(await source.received.first).factsChanged()
        await run.sampler.refreshFacts(of: "facts")
        #expect(await source.factReads == 0)
        #expect(await run.sampler.facts(StandInFacts.self) == .unknown(.notCovered))
        await run.stop()
    }

    @Test func `a facts answer that comes after the run was stopped is dropped, and a refresh returns at the stop`(
    ) async {
        let (source, run) = await Facts.started()
        let sampler = run.sampler
        await source.set(facts: Facts.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await Facts.until(source, factReads: 2)
        run.task.cancel()
        await refresh.wait()
        #expect(refresh.hasReturned)
        await source.releaseFacts()
        await run.stop()
        #expect(await run.sampler.facts(StandInFacts.self) == .known(Facts.one))
        // Outside a run nothing is read.
        await run.sampler.refreshFacts()
        #expect(await source.factReads == 2)
    }
}
