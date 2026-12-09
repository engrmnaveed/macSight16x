// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The facts the sampler keeps for each source, read when they may have changed and read under the same rules as
/// capabilities. Time is the test's clock; reads of facts are held with gates, never with real time.
@Suite(.timeLimit(.minutes(1)))
struct VitalsSamplerFactsTests {
    typealias Asking = VitalsSamplerAskingTests

    static let one = StandInFacts(count: 1)
    static let two = StandInFacts(count: 2)
    static let three = StandInFacts(count: 3)
    static let wider = SourceCapabilities(coverage: [StandIn.value: .exact, StandIn.other: .exact])

    /// Returns once a source's facts have been read this many times, or when the test is cancelled.
    static func until(_ source: TableSource, factReads count: Int) async {
        while !Task.isCancelled, await source.factReads < count {
            await Task.yield()
        }
    }

    /// Returns once the sampler gives these facts, or when the test is cancelled.
    static func until(_ sampler: VitalsSampler<ManualClock>, gives facts: Observed<StandInFacts>) async {
        while !Task.isCancelled, await sampler.facts(StandInFacts.self) != facts {
            await Task.yield()
        }
    }

    /// A watched source with facts, its first answer and read done, and its facts read once, with every update of the
    /// start taken. The first read and the first facts read run at the same time, so either can be published first:
    /// both are waited for, and no update of the start is left for the test to read.
    static func started(with facts: StandInFacts = one) async -> (TableSource, SamplerRun) {
        let clock = ManualClock()
        let source = TableSource("facts", clock: clock)
        await source.set(facts: facts)
        var run = await SamplerRun.start([source], watched: ["facts"], clock: clock)
        let first = run.sampled("facts", at: 0, value: 1)
        var awaited: [VitalsUpdate] = [.capabilitiesChanged("facts", StandIn.coverage()), first, .factsChanged("facts")]
        while !Task.isCancelled, !awaited.isEmpty, let update = await run.next(1, includingFacts: true).first {
            #expect(awaited.contains(update))
            awaited.removeAll { $0 == update }
        }
        #expect(await run.sampler.facts(StandInFacts.self) == .known(facts))
        await clock.waitForSleepers(until: [1])
        return (source, run)
    }

    @Test func `facts are not reported before the source answers, then kept, and each change is published once`(
    ) async throws {
        let clock = ManualClock()
        let source = TableSource("facts", clock: clock)
        await source.set(facts: Self.one)
        await source.setAsksHeld(from: 1)
        var run = await SamplerRun.start([source], watched: ["facts"], clock: clock)
        await Asking.until(source, askedTimes: 1)
        #expect(await run.sampler.facts(StandInFacts.self) == .unknown(.notReported))
        await source.releaseAsks()
        #expect(await run.next(3, includingFacts: true).contains(.factsChanged("facts")))
        #expect(await run.sampler.facts(StandInFacts.self) == .known(Self.one))
        let requests = try #require(await source.received.first)

        // Asked again with nothing changed: read, and nothing published.
        await clock.waitForSleepers(until: [1])
        requests.factsChanged()
        clock.advance(to: 1)
        await Self.until(source, factReads: 2)
        // Changed: read, and published once.
        await clock.waitForSleepers(until: [2])
        await source.set(facts: Self.two)
        requests.factsChanged()
        clock.advance(to: 2)
        await Self.until(run.sampler, gives: .known(Self.two))
        // A change of capabilities after both marks the end of what was published.
        await source.set(table: Self.wider)
        await run.sampler.refreshCapabilities(of: "facts")
        var published: [VitalsUpdate] = []
        while !Task.isCancelled, let update = await run.next(1, includingFacts: true).first {
            published.append(update)
            if update == .capabilitiesChanged("facts", Self.wider) {
                break
            }
        }
        #expect(published.count(where: { $0 == .factsChanged("facts") }) == 1)
        #expect(await source.factReads == 3)
        await run.stop()
    }

    @Test func `facts are not covered for no such source, an unavailable one, one without facts or another kind`(
    ) async {
        let clock = ManualClock()
        let withFacts = TableSource("facts", clock: clock)
        await withFacts.set(facts: Self.one)
        let run = await SamplerRun.start([withFacts], watched: ["facts"], clock: clock)
        await Self.until(run.sampler, gives: .known(Self.one))
        #expect(await run.sampler.facts(ElsewhereFacts.self) == .unknown(.notCovered))
        #expect(await run.sampler.facts(OtherStandInFacts.self) == .unknown(.notCovered))
        await run.stop()

        let unavailable = TableSource("facts", table: .unavailable(.hardwareAbsent), clock: clock)
        await unavailable.set(facts: Self.one)
        var gone = await SamplerRun.start([unavailable], clock: ManualClock())
        _ = await gone.next(1)
        #expect(await gone.sampler.facts(StandInFacts.self) == .unknown(.notCovered))
        #expect(await unavailable.factReads == 0)
        await gone.stop()

        let none = TableSource("facts")
        let plain = await SamplerRun.start([none])
        await Self.until(none, factReads: 1)
        while !Task.isCancelled, await plain.sampler.facts(StandInFacts.self) == .unknown(.notReported) {
            await Task.yield()
        }
        #expect(await plain.sampler.facts(StandInFacts.self) == .unknown(.notCovered))
        await plain.stop()
    }

    @Test func `a thousand calls make one read of facts, and calls during a read one more, never two at once`(
    ) async throws {
        let (source, run) = await Self.started()
        let clock = run.clock
        let requests = try #require(await source.received.first)
        await source.setFactsHeld(true)
        for _ in 0 ..< 1000 {
            requests.factsChanged()
        }
        clock.advance(to: 1)
        await Self.until(source, factReads: 2)
        // A thousand more while the read is held are taken at the next second, as one read to follow.
        for _ in 0 ..< 1000 {
            requests.factsChanged()
        }
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        while !Task.isCancelled, await !run.sampler.factAsks.isRemembered("facts") {
            await Task.yield()
        }
        await source.setFactsHeld(false)
        await source.releaseFacts()
        await Self.until(source, factReads: 3)
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        await clock.waitForSleepers(until: [4])
        #expect(await source.factReads == 3)
        #expect(await source.mostFactReadsUnderWay == 1)
        await run.stop()
    }

    @Test func `a facts read that does not return holds back no other source, and no read`() async {
        let clock = ManualClock()
        let held = TableSource("facts", clock: clock)
        await held.set(facts: Self.one)
        await held.setFactsHeld(true)
        let other = TableSource("other", clock: clock)
        var run = await SamplerRun.start([held, other], watched: ["facts", "other"], clock: clock)
        _ = await run.next(4)
        await Self.until(other, factReads: 1)
        for second in [1.0, 2.0, 3.0] {
            await clock.waitForSleepers(until: [second])
            clock.advance(to: second)
            let updates = await run.next(2)
            #expect(updates.contains(run.sampled("facts", at: second, value: 1)))
            #expect(updates.contains(run.sampled("other", at: second, value: 1)))
        }
        #expect(await run.sampler.facts(StandInFacts.self) == .unknown(.notReported))
        await held.releaseFacts()
        await Self.until(run.sampler, gives: .known(Self.one))
        await run.stop()
    }

    @Test func `a facts read that fails leaves the facts the run has`() async {
        let (source, run) = await Self.started()
        await source.setFailsFacts(true)
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await refresh.wait()
        #expect(refresh.hasReturned)
        #expect(await source.factReads == 2)
        #expect(await run.sampler.facts(StandInFacts.self) == .known(Self.one))
        await run.stop()
    }

    @Test func `facts read for a source that became unavailable meanwhile are dropped, and its facts forgotten`(
    ) async {
        let (source, started) = await Self.started()
        var run = started
        let sampler = run.sampler
        // The next facts read says two, but only once the source has become unavailable.
        await source.set(facts: Self.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await Self.until(source, factReads: 2)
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
        let (source, run) = await Self.started()
        let (clock, sampler) = (run.clock, run.sampler)
        // The next facts read says two, and is held until the source has been unavailable and is back.
        await source.set(facts: Self.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        clock.advance(to: 1)
        await Self.until(source, factReads: 2)
        await source.set(table: .unavailable(.interfaceMissing))
        await sampler.refreshCapabilities(of: "facts")
        #expect(await sampler.facts(StandInFacts.self) == .unknown(.notCovered))

        // Back at the next second, with other facts: they are read once the held read has ended.
        await source.set(facts: Self.three)
        await source.set(table: StandIn.coverage())
        let back = BackgroundCall { await sampler.refreshCapabilities(of: "facts") }
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        await back.wait()
        #expect(await sampler.factAsks.isRemembered("facts"))

        // The held read ends with what the source told before it was lost, which is not applied. The read that follows
        // it is held too, so the facts can be looked at between the two.
        await source.releaseFacts()
        await Self.until(source, factReads: 3)
        #expect(await sampler.facts(StandInFacts.self) == .unknown(.notReported))
        await refresh.wait()
        await source.setFactsHeld(false)
        await source.releaseFacts()
        await Self.until(sampler, gives: .known(Self.three))
        await run.stop()
    }

    @Test func `the facts of a source that is not read are not read, and a refresh of them returns`() async throws {
        let clock = ManualClock()
        let source = TableSource("facts", table: .unavailable(.hardwareAbsent), clock: clock)
        await source.set(facts: Self.one)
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
        let (source, run) = await Self.started()
        let sampler = run.sampler
        await source.set(facts: Self.two)
        await source.setFactsHeld(true)
        let refresh = BackgroundCall { await sampler.refreshFacts(of: "facts") }
        run.clock.advance(to: 1)
        await Self.until(source, factReads: 2)
        run.task.cancel()
        await refresh.wait()
        #expect(refresh.hasReturned)
        await source.releaseFacts()
        await run.stop()
        #expect(await run.sampler.facts(StandInFacts.self) == .known(Self.one))
        // Outside a run nothing is read.
        await run.sampler.refreshFacts()
        #expect(await source.factReads == 2)
    }

    @Test func `facts that name another source are dropped`() async {
        let source = TableSource("facts")
        await source.set(facts: ElsewhereFacts(count: 1))
        let run = await SamplerRun.start([source], watched: ["facts"])
        await Self.until(source, factReads: 1)
        // The read is under way from its start until its answer has been dealt with.
        while !Task.isCancelled, await run.sampler.factAsks.isUnderWay("facts") {
            await Task.yield()
        }
        #expect(await run.sampler.factValues.isEmpty)
        #expect(await run.sampler.facts(ElsewhereFacts.self) == .unknown(.notCovered))
        await run.stop()
    }

    @Test func `facts never reach the rings or the metrics of a source`() async {
        let (_, run) = await Self.started()
        #expect(await run.sampler.metrics(of: "facts") == [StandIn.metric])
        await run.stop()
    }
}
