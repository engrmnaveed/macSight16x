// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Only the sampler's clock moves. A gate holds the call even after its caller is cancelled.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerDeadlineTests {
    typealias Asking = VitalsSamplerAskingTests
    typealias Sampler = VitalsSamplerTests

    @Test func `a stuck read leaves gaps while other sources keep time, then recovers without a restart`() async {
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let held = OffPoolSource("held", reader: reader, stuck: stuck)
        var run = await SamplerRun.start([held, CountingSource("cpu")], watched: ["held", "cpu"])
        let clock = run.clock
        _ = await run.next(3)
        await stuck.untilStarted()
        reader.expireCurrentRead()
        for second in 1 ... 14 {
            let time = Double(second)
            await clock.waitForSleepers(until: [time])
            clock.advance(to: time)
            #expect(await run.next(1) == [run.sampled("cpu", at: time, value: time + 1)])
        }
        await clock.waitForSleepers(until: [15])
        #expect(await run.sampler.gaps(of: "held", since: .distantPast).isEmpty)
        clock.advance(to: 15)
        await clock.waitForSleepers(until: [16])
        let gaps = await run.sampler.gaps(of: "held", since: .distantPast)
        guard !gaps.isEmpty else {
            Issue.record("The deadline passed without a gap")
            stuck.release()
            await run.stop()
            return
        }
        #expect(gaps == [Sampler.gap(clock, 0, 15, .sourceFailed)])
        let due = await run.next(2)
        #expect(due.contains(.missed("held", Sampler.gap(clock, 0, 15, .sourceFailed))))
        #expect(due.contains(run.sampled("cpu", at: 15, value: 16)))
        clock.advance(to: 16)
        let next = await run.next(2)
        #expect(next.contains(.missed("held", Sampler.gap(clock, 15, 16, .sourceFailed))))
        #expect(next.contains(run.sampled("cpu", at: 16, value: 17)))
        #expect(stuck.begun == 1)
        stuck.release()
        await reader.drained()
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        await clock.waitForSleepers(until: [17])
        #expect(await run.sampler.latestSample(of: "held") == nil)
        clock.advance(to: 17)
        #expect(await run.next(1) == [.missed("held", Sampler.gap(clock, 16, 17, .sourceFailed))])
        #expect(await run.next(2).contains(run.sampled("held", at: 17, value: 2)))
        await run.stop()
    }

    /// An asynchronous source that ignores cancellation until released.
    actor HeldSource: MetricSource {
        nonisolated let id: MetricSourceID = "held"
        let hold: Int
        let table: SourceCapabilities
        private(set) var contexts: [SampleContext] = []
        private(set) var discards = 0
        private var gate: CheckedContinuation<Void, Never>?

        init(hold: Int = 2, table: SourceCapabilities = StandIn.coverage()) {
            self.hold = hold
            self.table = table
        }

        func capabilities() -> SourceCapabilities {
            table
        }

        func sample(context: SampleContext) async -> MetricReadings {
            contexts.append(context)
            if contexts.count == hold {
                await withCheckedContinuation { gate = $0 }
            }
            return [StandIn.metric: .known(Double(contexts.count))]
        }

        func release() {
            gate?.resume()
            gate = nil
        }

        func discardAnswer() {
            discards += 1
        }

        func untilHeld() async {
            while !Task.isCancelled, gate == nil {
                await Task.yield()
            }
        }
    }
}

extension VitalsSamplerDeadlineTests {
    @Test(arguments: [14.999, 15, 15.001])
    func `a read must return before fifteen seconds`(seconds: Double) async {
        let source = HeldSource(hold: 1, table: VitalsSamplerFactsLossTests.minutely)
        let run = await SamplerRun.start([source])
        await source.untilHeld()
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: seconds, waking: false)
        await source.release()
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        #expect(await (run.sampler.latestSample(of: "held") != nil) == (seconds < 15))
        await run.stop()
    }

    @Test(arguments: [14.999, 15, 15.001])
    func `a request must return before fifteen seconds`(seconds: Double) async {
        let source = TableSource("held")
        await source.setAsksHeld(from: 1)
        let run = await SamplerRun.start([source])
        await Asking.until(source, askedTimes: 1)
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: seconds, waking: false)
        await source.releaseAsks()
        await VitalsSamplerLettingGoTests.untilAnswered(run.sampler, of: "held")
        #expect(await (run.sampler.capabilities(of: "held") != nil) == (seconds < 15))
        await run.stop()
    }

    @Test func `discarded counters cannot supply the next rate`() async throws {
        let clock = ManualClock()
        let source = CPUSource(levelCount: nil) {
            if clock.now.offset == .zero {
                clock.advance(to: 15.001, waking: false)
                return CPUSourceTests.before
            }
            return CPUSourceTests.after
        }
        var run = await SamplerRun.start([source], clock: clock)
        _ = await run.next(2)
        await run.stop()
        let next = try await source.sample(context: CPUFixtures.continuous)
        #expect(CPUFixtures.group(next, .machine) == CPUFixtures.unknownGroup)
    }

    @Test func `a delayed gap covers only watched slots`() async {
        let source = HeldSource(hold: 1, table: VitalsSamplerRestingTests.table)
        let run = await SamplerRun.start([source], watched: ["held"])
        let (clock, sampler) = (run.clock, run.sampler)
        await source.untilHeld()
        for (stop, resume) in [(0.5, 9.0), (10.5, 13.0)] {
            await clock.waitForSleepers(until: [stop + 1.5])
            clock.advance(to: stop)
            await sampler.setAttention(.background)
            clock.advance(to: resume)
            await sampler.setAttention(VitalsAttention(watched: ["held"]))
            await clock.waitForSleepers(until: [resume + 1])
            clock.advance(to: resume + 1)
        }
        await clock.waitForSleepers(until: [15])
        clock.advance(to: 15)
        await clock.waitForSleepers(until: [16])
        #expect(await sampler.gaps(of: "held", since: .distantPast) == [
            Sampler.gap(clock, 0, 2, .sourceFailed),
            Sampler.gap(clock, 10, 12, .sourceFailed),
            Sampler.gap(clock, 14, 15, .sourceFailed),
        ])
        await source.release()
        await run.stop()
    }

    @Test func `a refresh never waits on an expired request`() async {
        let source = TableSource("held")
        await source.setAsksHeld(from: 1)
        let run = await SamplerRun.start([source])
        let sampler = run.sampler
        await Asking.until(source, askedTimes: 1)
        await run.clock.waitForSleepers(until: [15])
        run.clock.advance(to: 15)
        await run.clock.waitForSleepers(until: [60])
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "held") }
        await Asking.untilRemembered("held", by: sampler)
        #expect(await sampler.answerWaiters.isEmpty)
        await source.releaseAsks()
        await refresh.wait()
        await run.stop()
    }

    @Test func `a read ignoring cancellation never overlaps or supplies the baseline for the next read`() async {
        let source = HeldSource()
        var run = await SamplerRun.start([source])
        let (clock, sampler) = (run.clock, run.sampler)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 5)
        while !Task.isCancelled, await source.contexts.count < 2 {
            await Task.yield()
        }
        for second in [10.0, 15, 20, 25] {
            await clock.waitForSleepers(until: [second])
            clock.advance(to: second)
        }
        await clock.waitForSleepers(until: [30])
        #expect(await sampler.gaps(of: "held", since: .distantPast) == [Sampler.gap(clock, 5, 25, .sourceFailed)])
        #expect(await source.contexts.count == 2)
        await source.release()
        while !Task.isCancelled, await sampler.schedule.continuity(of: "held") != nil {
            await Task.yield()
        }
        #expect(await sampler.latestSample(of: "held")?.time == clock.date(0))
        clock.advance(to: 30)
        while !Task.isCancelled, await source.contexts.count < 3 {
            await Task.yield()
        }
        #expect(await source.contexts.last == SampleContext(
            time: clock.date(30), sincePrevious: .seconds(30), isContinuous: false
        ))
        await run.stop()
    }

    @Test(arguments: [false, true])
    func `a late sample or loss of interface cannot cross the deadline even on a slow rule`(lost: Bool) async {
        let clock = ManualClock()
        let source = TableSource("disk", table: VitalsSamplerFactsLossTests.minutely, clock: clock)
        await source.setReads(take: .seconds(30))
        if lost {
            await source.setReadsUnavailable(.interfaceMissing)
        }
        var run = await SamplerRun.start([source], clock: clock)
        _ = await run.next(1)
        await VitalsSamplerLettingGoTests.until(source, reads: 1)
        // The sampler must wake for the deadline even though its next slot is a minute away.
        guard await run.sampler.nap?.until.offset == .seconds(15) else {
            Issue.record("No wakeup for the read's deadline")
            await run.stop()
            return
        }
        await clock.waitForSleepers(until: [15, 30])
        // In the second case the call and the deadline wake together, as after a sleep.
        clock.advance(to: lost ? 30 : 15)
        #expect(await run.next(1) == [.missed("disk", Sampler.gap(clock, 0, lost ? 30 : 15, .sourceFailed))])
        // The gap can arrive before the cancelled call has returned to the sampler.
        while !Task.isCancelled, await run.sampler.schedule.continuity(of: "disk") != nil {
            await Task.yield()
        }
        #expect(await run.sampler.latestSample(of: "disk") == nil)
        #expect(await run.sampler.points(of: StandIn.metric, since: .distantPast).isEmpty)
        #expect(await run.sampler.capabilities(of: "disk") == VitalsSamplerFactsLossTests.minutely)
        await run.stop()
    }

    @Test func `a first request that times out leaves no table and is retried at the minute`() async {
        let clock = ManualClock()
        let source = TableSource("gpu", clock: clock)
        await source.setAsks(from: 1, take: .seconds(30))
        var run = await SamplerRun.start([source], watched: ["gpu"], clock: clock)
        await Asking.until(source, askedTimes: 1)
        guard await run.sampler.nap?.until.offset == .seconds(15) else {
            Issue.record("No wakeup for the first request's deadline")
            await run.stop()
            return
        }
        await clock.waitForSleepers(until: [15, 30])
        clock.advance(to: 15)
        await clock.waitForSleepers(until: [60])
        await VitalsSamplerLettingGoTests.untilAnswered(run.sampler, of: "gpu")
        #expect(await run.sampler.capabilities(of: "gpu") == nil)
        #expect(await source.reads == 0)
        #expect(await source.factReads == 0)
        await source.setAsks(from: 3, take: .seconds(30))
        clock.advance(to: 60)
        #expect(await run.next(2) == [
            .capabilitiesChanged("gpu", StandIn.coverage()),
            run.sampled("gpu", at: 60, value: 1),
        ])
        #expect(await source.asks == 2)
        await run.stop()
    }

    @Test func `a held request releases refreshes at its deadline and its answer changes nothing`() async {
        let source = TableSource("gpu")
        let other = TableSource("other", table: .unavailable(.hardwareAbsent))
        var run = await SamplerRun.start([source, other], watched: ["gpu"])
        let (sampler, clock) = (run.sampler, run.clock)
        _ = await run.next(3)
        await source.setAsksHeld(from: 2)
        await other.setAsksHeld(from: 2)
        await source.set(table: .unavailable(.interfaceMissing))
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "gpu") }
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        await Asking.until(source, askedTimes: 2)
        _ = await run.next(1)
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        let queued = BackgroundCall { await sampler.refreshCapabilities() }
        await Asking.untilRemembered("gpu", by: sampler)
        await Asking.until(other, askedTimes: 2)
        for second in 2 ... 16 {
            if second > 2 {
                clock.advance(to: Double(second))
            }
            #expect(await run.next(1) == [run.sampled("gpu", at: Double(second), value: 1)])
            await clock.waitForSleepers(until: [Double(second + 1)])
        }
        #expect(await sampler.answerWaiters.count == 1)
        #expect(await source.asks == 2)
        await source.set(table: StandIn.coverage())
        await source.releaseAsks(butHoldFrom: 3)
        await Asking.until(source, askedTimes: 3)
        #expect(await sampler.capabilities(of: "gpu") == StandIn.coverage())
        #expect(await sampler.latestSample(of: "gpu")?.time == clock.date(16))
        #expect(await source.mostAsksUnderWay == 1)
        // The refresh of both sources still needed the other answer. It must not start waiting for the GPU again.
        await other.releaseAsks()
        await VitalsSamplerLettingGoTests.untilAnswered(sampler, of: "other")
        #expect(await sampler.answerWaiters.isEmpty)
        await source.releaseAsks()
        await refresh.wait()
        await queued.wait()
        await run.stop()
    }
}
