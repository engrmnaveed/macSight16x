// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

/// Erasing the sampler's hour (docs/engineering/architecture.md §6.4): what goes, what stays, and that nothing from
/// before comes back, with a read under way, slots skipped, no run in progress or the Mac's clock set back. On a clock
/// the tests move by hand, as in `VitalsSamplerTests`.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerErasingTests {
    static let cpu = VitalsSamplerTests.cpu

    static func gap(_ clock: ManualClock, _ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap {
        VitalsSamplerTests.gap(clock, from, to, reason)
    }

    /// The dates of the readings held.
    static func times(_ run: SamplerRun) async -> [Date] {
        await run.sampler.points(of: StandIn.metric, since: .distantPast).map(\.time)
    }

    // MARK: - What goes and what stays

    @Test func `an erase leaves no reading and no gap, and the source is read at the next whole second`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        // A late wakeup, for a gap.
        run.clock.advance(to: 12.3)
        #expect(await run.next(2) == [
            .missed(Self.cpu, Self.gap(run.clock, 5, 10, .notRunning)),
            run.sampled("cpu", at: 12.3, value: 2),
        ])
        await run.clock.waitForSleepers(until: [15])

        await run.sampler.eraseHistory()
        #expect(await Self.times(run).isEmpty)
        #expect(await run.sampler.points(of: StandIn.metric, last: 10).isEmpty)
        #expect(await run.sampler.latest(of: StandIn.metric) == nil)
        #expect(await run.sampler.latestSample(of: "cpu") == nil)
        #expect(await run.sampler.metrics(of: "cpu").isEmpty)
        #expect(await run.sampler.gaps(of: "cpu", since: .distantPast).isEmpty)
        #expect(await run.sampler.capabilities(of: "cpu") == StandIn.coverage())

        // An extra read at 13 s; the source's own slots stay where they were.
        await run.clock.waitForSleepers(until: [13])
        run.clock.advance(to: 13)
        #expect(await run.next(2) == [.historyErased, run.sampled("cpu", at: 13, value: 3)])
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: 15)
        #expect(await run.next(1) == [run.sampled("cpu", at: 15, value: 4)])
        #expect(await Self.times(run) == [run.clock.date(13), run.clock.date(15)])
        await run.stop()
    }

    @Test func `facts are kept: they say how the Mac is now`() async {
        let source = TableSource("facts")
        await source.set(facts: StandInFacts(count: 1))
        var run = await SamplerRun.start([source])
        _ = await run.next(3, includingFacts: true)
        #expect(await run.sampler.facts(StandInFacts.self) == .known(StandInFacts(count: 1)))
        await run.sampler.eraseHistory()
        #expect(await run.sampler.facts(StandInFacts.self) == .known(StandInFacts(count: 1)))
        await run.stop()
    }

    @Test func `the first rate after an erase is worked out since the read before it`() async {
        let clock = ManualClock()
        let counter = CounterSource("net", clock: clock)
        var run = await SamplerRun.start([counter], clock: clock)
        #expect(await run.next(2).count == 2)
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 2.5)
        await run.sampler.eraseHistory()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(2).count == 2)
        #expect(await counter.contexts.last == SampleContext(
            time: clock.date(3),
            sincePrevious: .seconds(3),
            isContinuous: true
        ))
        #expect(await run.sampler.points(of: CounterSource.metric, since: .distantPast).map(\.value) == [.known(100)])
        await run.stop()
    }

    // MARK: - What was under way

    /// The read begins at 0 s and ends at 2.5 s; the erase is at 1.2 s. The slots skipped while it ran are a gap that
    /// began at 1 s, and is recorded from the erase on.
    @Test func `a read under way at the erase leaves no reading, and the slots it skipped are a gap from the erase on`(
    ) async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .milliseconds(2500))
        var run = await SamplerRun.start([slow], watched: ["slow"], clock: clock)
        await clock.waitForSleepers(until: [1, 2.5])
        clock.advance(to: 1)
        await clock.waitForSleepers(until: [2, 2.5])
        clock.advance(to: 1.2)
        await run.sampler.eraseHistory()
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [2.5, 3])
        clock.advance(to: 2.5)
        await clock.waitForSleepers(until: [3])
        #expect(await Self.times(run).isEmpty)
        #expect(await run.sampler.latestSample(of: "slow") == nil)
        clock.advance(to: 3)
        await clock.waitForSleepers(until: [4, 5.5])
        clock.advance(to: 5.5)
        #expect(await run.next(4) == [
            .capabilitiesChanged("slow", StandIn.coverage()),
            .historyErased,
            .missed("slow", Self.gap(clock, 1.2, 3, .fellBehind)),
            run.sampled("slow", at: 3, value: 2),
        ])
        #expect(await Self.times(run) == [clock.date(3)])
        await run.stop()
    }

    /// The read begins at 0 s and fails at 7 s. Its slot ended at 5 s, before the erase, so its failure says nothing.
    /// The slot at 5 s was skipped, and its gap is whole when the erase was at its start.
    @Test(arguments: [5.0, 6.0])
    func `a gap that ended before the erase is not recorded, and one that ends after it begins there`(
        erasedAt: Double
    ) async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .seconds(7), failsReads: true)
        var run = await SamplerRun.start([slow], clock: clock)
        await clock.waitForSleepers(until: [5, 7])
        clock.advance(to: 5)
        await clock.waitForSleepers(until: [7, 10])
        clock.advance(to: erasedAt)
        await run.sampler.eraseHistory()
        clock.advance(to: 7)
        #expect(await run.next(3) == [
            .capabilitiesChanged("slow", StandIn.coverage()),
            .historyErased,
            .missed("slow", Self.gap(clock, erasedAt, 10, .fellBehind)),
        ])
        #expect(await run.sampler.gaps(of: "slow", since: .distantPast) == [Self.gap(
            clock,
            erasedAt,
            10,
            .fellBehind
        )])
        await run.stop()
    }

    // MARK: - Between runs

    @Test func `after an erase between two runs, the second says nothing of the time before it`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        await run.stop()
        run.clock.advance(to: 50)
        await run.sampler.eraseHistory()
        run.clock.advance(to: 100)
        run.start()
        #expect(await run.next(2) == [.historyErased, run.sampled("cpu", at: 100, value: 2)])
        #expect(await run.sampler.gaps(of: "cpu", since: .distantPast).isEmpty)
        await run.stop()
    }

    // MARK: - The Mac's clock set back

    /// Set back to before the erase, the clock gives the erase itself, and what was read before it, dates that repeat:
    /// neither the read under way nor the gap is judged by them.
    @Test(arguments: [false, true])
    func `with the clock set back to before the erase, nothing from before it comes back`(
        failsReads: Bool
    ) async {
        let clock = ManualClock()
        let slow = SlowSource("slow", clock: clock, takes: .seconds(7), failsReads: failsReads)
        var run = await SamplerRun.start([slow], clock: clock)
        await clock.waitForSleepers(until: [5, 7])
        clock.advance(to: 5)
        await clock.waitForSleepers(until: [7, 10])
        clock.advance(to: 6)
        await run.sampler.eraseHistory()
        clock.setBackDates(by: 3600)
        clock.advance(to: 7)
        let left = Self.gap(clock, 6 - 3600, 10 - 3600, .fellBehind)
        #expect(await run.next(3) == [
            .capabilitiesChanged("slow", StandIn.coverage()),
            .historyErased,
            .missed("slow", left),
        ])
        #expect(await Self.times(run).isEmpty)
        #expect(await run.sampler.gaps(of: "slow", since: .distantPast) == [left])
        await run.stop()
    }

    /// Set forward by less than an hour after the erase, the dates of what is read next jump, and nothing is held back.
    @Test func `with the clock set forward after the erase, what is read next is kept`() async {
        var run = await SamplerRun.start([CountingSource("cpu")])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 1.5)
        await run.sampler.eraseHistory()
        run.clock.setBackDates(by: -1800)
        await run.clock.waitForSleepers(until: [2])
        run.clock.advance(to: 2)
        #expect(await run.next(2) == [.historyErased, run.sampled("cpu", at: 1802, value: 2)])
        #expect(await Self.times(run) == [run.clock.date(1802)])
        await run.stop()
    }
}
