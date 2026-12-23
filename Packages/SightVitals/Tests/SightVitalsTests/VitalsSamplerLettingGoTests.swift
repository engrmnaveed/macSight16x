// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The order a source that is used only while watched can rely on once it has been told to let go: it has let go, then
/// it is asked what it can tell, then it has answered, and only then is it read, for its figures or its facts. Nothing
/// begun before it was told can shorten that, however late it ends.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerLettingGoTests {
    typealias Asking = VitalsSamplerAskingTests
    typealias Resting = VitalsSamplerRestingTests

    static let watched = VitalsAttention(watched: ["facts"])

    static func source() async -> TableSource {
        let source = TableSource("facts", table: Resting.table, isUsedOnlyWhileWatched: true)
        await source.set(facts: StandInFacts(count: 1))
        return source
    }

    /// Returns once no request to the source is under way, or when the test is cancelled because its time is up.
    static func untilAnswered(_ sampler: VitalsSampler<ManualClock>, of source: MetricSourceID = "facts") async {
        while !Task.isCancelled, await sampler.capabilityAsks.isUnderWay(source) {
            await Task.yield()
        }
    }

    /// A run that asked the source at its start, with that request held, and that told it to let go at 10 seconds.
    static func toldToLetGo(_ source: TableSource) async -> SamplerRun {
        await source.setAsksHeld(from: 1)
        let run = await SamplerRun.start([source], watched: ["facts"])
        await Asking.until(source, askedTimes: 1)
        await run.clock.waitForSleepers(until: [3600])
        await run.sampler.setAttention(.background)
        await run.clock.waitForSleepers(until: [10])
        run.clock.advance(to: 10)
        await Resting.untilLetGo(source, times: 1)
        await run.clock.waitForSleepers(until: [3610])
        run.clock.advance(to: 10.5)
        return run
    }

    @Test func `an answer to a request from before it let go is void, even when someone looks again by then`() async {
        let source = await Self.source()
        var run = await Self.toldToLetGo(source)
        let sampler = run.sampler
        let table = StandIn.coverage(SamplingRule(whileWatched: .seconds(3), otherwise: nil))
        await source.set(table: table)
        await sampler.setAttention(Self.watched)
        // The first answer comes only now, and the new request starts after it.
        await source.releaseAsks(butHoldFrom: 2)
        await Asking.until(source, askedTimes: 2)
        // Nothing is due on the strength of that answer, and it is not known to anyone.
        #expect(await sampler.nextWake() == nil)
        #expect(await sampler.capabilities(of: "facts") == nil)
        await sampler.refreshFacts(of: "facts")
        #expect(await (source.reads, source.factReads) == (0, 0))

        // In a later second, since its facts are not asked for twice in one.
        run.clock.advance(to: 12.5)
        await source.releaseAsks()
        #expect(await run.next(1) == [.capabilitiesChanged("facts", table)])
        await VitalsSamplerFactsTests.until(source, factReads: 1)
        await run.clock.waitForSleepers(until: [13])
        run.clock.advance(to: 13)
        #expect(await run.next(1) == [run.sampled("facts", at: 13, value: 1)])
        #expect(await source.steps == [
            .asked, .toldToLetGo, .hasLetGo, .answered, .asked, .answered, .factsRead, .read,
        ])
        await run.stop()
    }

    /// How far a source that was told to let go has come when a read from before ends.
    enum Progress: CaseIterable {
        case isLettingGo, isAskedAgain, hasAnswered
    }

    /// Someone looks again before that read ends.
    @Test(arguments: Progress.allCases)
    func `a read from before it let go that ends by calling it unavailable does not undo the new answer`(
        progress: Progress
    ) async {
        let clock = ManualClock()
        let source = TableSource("facts", table: Resting.table, clock: clock, isUsedOnlyWhileWatched: true)
        await source.setReads(take: .milliseconds(11800))
        await source.setReadsUnavailable(.interfaceMissing)
        var run = await SamplerRun.start([source], watched: ["facts"], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged("facts", Resting.table)])
        await Self.until(source, reads: 1)
        await source.setReads(take: nil)
        await source.setReadsUnavailable(nil)
        await run.sampler.setAttention(.background)
        while !Task.isCancelled, await run.sampler.nextWake() != 10 {
            await Task.yield()
        }
        if progress == .isLettingGo {
            await source.setLetGoHeld()
        }
        clock.advance(to: 10)
        await Resting.untilLetGo(source, times: 1)
        if progress == .isAskedAgain {
            await source.setAsksHeld(from: 2)
        }
        clock.advance(to: 11.5)
        await run.sampler.setAttention(Self.watched)
        if progress != .isLettingGo {
            await Asking.until(source, askedTimes: 2)
        }
        if progress == .hasAnswered {
            await Self.untilAnswered(run.sampler)
        }
        clock.advance(to: 11.8)
        #expect(await run.next(1) == [.missed("facts", VitalsSamplerTests.gap(clock, 0, 2, .sourceFailed))])
        #expect(await run.sampler.capabilities(of: "facts") == Resting.table)
        await source.releaseLetGo()
        await Asking.until(source, askedTimes: 2)
        await source.releaseAsks()
        await Self.untilAnswered(run.sampler)
        // Undone, that answer would leave the source unavailable, and next asked at 60 seconds.
        #expect(await run.sampler.capabilities(of: "facts") == Resting.table)
        #expect(await run.sampler.nextWake() ?? 60 <= 12)
        await clock.waitForSleepers(until: [12])
        clock.advance(to: 12)
        #expect(await run.next(1) == [run.sampled("facts", at: 12, value: 1)])

        // What a read from after says counts, as for any source.
        await source.setReadsUnavailable(.interfaceMissing)
        await clock.waitForSleepers(until: [14])
        clock.advance(to: 14)
        #expect(await run.next(2) == [
            .missed("facts", VitalsSamplerTests.gap(clock, 14, 16, .sourceFailed)),
            .capabilitiesChanged("facts", .unavailable(.interfaceMissing)),
        ])
        await run.stop()
    }

    static func until(_ source: TableSource, reads count: Int) async {
        while !Task.isCancelled, await source.reads < count {
            await Task.yield()
        }
    }

    @Test func `the new request waits until it has let go, even when an older one ends first`() async {
        let source = await Self.source()
        await source.setLetGoHeld()
        var run = await Self.toldToLetGo(source)
        await run.sampler.setAttention(Self.watched)
        await source.releaseAsks()
        await Self.untilAnswered(run.sampler)
        #expect(await run.sampler.nextWake() == nil)
        #expect(await source.asks == 1)

        await source.releaseLetGo()
        #expect(await run.next(1) == [.capabilitiesChanged("facts", Resting.table)])
        await VitalsSamplerFactsTests.until(source, factReads: 1)
        await run.clock.waitForSleepers(until: [11])
        run.clock.advance(to: 11)
        _ = await run.next(1)
        #expect(await source.steps == [
            .asked, .toldToLetGo, .answered, .hasLetGo, .asked, .answered, .factsRead, .read,
        ])
        await run.stop()
    }

    /// The facts the source gave are kept while it rests and into the next run, as is what it can tell, so neither
    /// says that it can be read.
    @Test func `its facts are read only once it has answered again, in the same run and in the next`() async {
        let source = await Self.source()
        var run = await SamplerRun.start([source], watched: ["facts"])
        let sampler = run.sampler
        _ = await run.next(2)
        await VitalsSamplerFactsTests.until(source, factReads: 1)
        await run.clock.waitForSleepers(until: [2])
        await sampler.setAttention(.background)
        run.clock.advance(to: 10)
        await Resting.untilLetGo(source, times: 1)
        // Someone wants them while it rests, so a read of them is owed when it is watched again.
        await sampler.refreshFacts(of: "facts")
        await source.setAsksHeld(from: 2)
        run.clock.advance(to: 20.5)
        await sampler.setAttention(Self.watched)
        await Asking.until(source, askedTimes: 2)
        // Each in a later second, since its facts are not asked for twice in one.
        run.clock.advance(to: 21.5)
        await sampler.refreshFacts(of: "facts")
        #expect(await source.factReads == 1)
        run.clock.advance(to: 22.5)
        await source.releaseAsks(butHoldFrom: 3)
        await VitalsSamplerFactsTests.until(source, factReads: 2)
        await run.stop()

        run.start()
        await Asking.until(source, askedTimes: 3)
        await sampler.refreshFacts(of: "facts")
        #expect(await source.factReads == 2)
        run.clock.advance(to: 24.5)
        await source.releaseAsks()
        await VitalsSamplerFactsTests.until(source, factReads: 3)
        await run.stop()
    }
}
