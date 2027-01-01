// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The sampler with a source whose read never returns. The read goes through an off-pool reader, as every source's
/// blocking read does, and is held with a gate: the sampler's clock is moved by hand, and nothing waits on real time.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerStuckReadTests {
    static let patient = Duration.seconds(3600)

    static func gap(_ clock: ManualClock, _ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap {
        VitalsSamplerTests.gap(clock, from, to, reason)
    }

    @Test func `a read that never returns holds up neither another source nor the sampler's stop`() async {
        let clock = ManualClock()
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let held = OffPoolSource("held", reader: reader, stuck: stuck)
        var run = await SamplerRun.start([CountingSource("cpu"), held], watched: ["cpu", "held"], clock: clock)
        // The two sources answer in no fixed order, and each is read as soon as it has answered.
        #expect(await run.next(3).contains(run.sampled("cpu", at: 0, value: 1)))
        await stuck.untilStarted()

        // The other source keeps its schedule while the read is stuck.
        for second in [1.0, 2.0, 3.0] {
            await clock.waitForSleepers(until: [second])
            clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }

        // Stopping returns while the read is still stuck: the reader answers the cancelled read at once, and the
        // source's time without a sample is recorded.
        await run.stop()
        #expect(stuck.begun == 1)
        #expect(await run.next(2) == [
            .missed("held", Self.gap(clock, 0, 1, .sourceFailed)),
            .missed("held", Self.gap(clock, 1, 4, .fellBehind)),
        ])

        // A new run reads the other source at once, and the stuck source as soon as its old read returns.
        run.start()
        #expect(await run.next(1) == [run.sampled("cpu", at: 3, value: 5)])
        while !Task.isCancelled, reader.waitingCallers == 0 {
            await Task.yield()
        }
        stuck.release()
        #expect(await run.next(1) == [run.sampled("held", at: 3, value: 2)])
        await run.stop()
    }

    @Test func `of two sources on one reader, a stuck read costs the other gaps, and both go on when it returns`(
    ) async {
        let clock = ManualClock()
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        // The first source's second read, at 1 s, never returns. The second is due every other second, so its
        // reads at 2 s and 4 s find the reader held.
        let first = OffPoolSource("first", reader: reader, stuck: stuck, onRead: 2)
        let second = OffPoolSource(
            "second",
            reader: reader,
            rule: SamplingRule(whileWatched: .seconds(2), otherwise: .seconds(10))
        )
        var run = await SamplerRun.start([first, second], watched: ["first", "second"], clock: clock)
        let started = await run.next(4)
        #expect(started.contains(run.sampled("first", at: 0, value: 1)))
        #expect(started.contains(run.sampled("second", at: 0, value: 2))
            || started.contains(run.sampled("second", at: 0, value: 1)))
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        await stuck.untilStarted()

        // At 2 s the second source's read waits behind the stuck one. Once that is overdue, the read is let go: a gap.
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        while !Task.isCancelled, reader.waitingCallers == 0 {
            await Task.yield()
        }
        reader.expireCurrentRead()
        await run.untilFailed("second", at: 2)

        // At 4 s its read fails at once, without waiting.
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        await clock.waitForSleepers(until: [4])
        clock.advance(to: 4)
        #expect(await run.next(1) == [.missed("second", Self.gap(clock, 2, 4, .sourceFailed))])
        await run.untilFailed("second", at: 4)
        #expect(reader.waitingCallers == 0)

        // The stuck read returns: its sample is kept with the slots it missed, and both sources read again.
        await clock.waitForSleepers(until: [5])
        stuck.release()
        #expect(await run.next(2) == [
            .sampled(MetricSample(source: "first", time: clock.date(1), readings: [StandIn.metric: .known(2)])),
            .missed("first", Self.gap(clock, 2, 5, .fellBehind)),
        ])
        clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("first", at: 5, value: 3)])
        await clock.waitForSleepers(until: [6])
        clock.advance(to: 6)
        #expect(await run.next(1) == [.missed("second", Self.gap(clock, 4, 6, .sourceFailed))])
        let resumed = await run.next(2)
        #expect(resumed.contains { update in
            guard case let .sampled(sample) = update else { return false }
            return sample.source == "second" && sample.time == clock.date(6)
        })
        await run.stop()
    }
}
