// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// A gap is as long as the slots it stands for: from the start of the first missed slot to the start of the slot
/// after the last, at the interval in force. It is never of zero length.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerGapLengthTests {
    typealias Sampler = VitalsSamplerTests

    /// Read every five seconds, watched or not.
    static let everyFive = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(5))

    static func length(_ gap: ObservationGap) -> TimeInterval {
        gap.to.timeIntervalSince(gap.from)
    }

    @Test(arguments: [1, 5])
    func `one failed read is a gap one interval long`(interval: Int) async {
        let rule = SamplingRule(whileWatched: .seconds(interval), otherwise: nil)
        let failing = ScriptedSource("disk", rule: rule, script: [nil, .readFailed])
        var run = await SamplerRun.start([failing], watched: ["disk"])
        let slot = Double(interval)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [slot])
        run.clock.advance(to: slot)
        await run.untilFailed("disk", at: slot)
        #expect(await run.sampler.gaps(of: "disk", since: .distantPast).isEmpty)
        await run.clock.waitForSleepers(until: [2 * slot])
        run.clock.advance(to: 2 * slot)

        let gap = Sampler.gap(run.clock, slot, 2 * slot, .sourceFailed)
        #expect(await run.next(1) == [.missed("disk", gap)])
        #expect(Self.length(gap) == slot)
        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [gap])

        // The next read is at the gap's end.
        #expect(await run.next(1) == [run.sampled("disk", at: 2 * slot, value: 3)])
        await run.stop()
    }

    @Test func `one slot skipped while a read ran is a gap one interval long`() async {
        let clock = ManualClock()
        // On a five-second rule a read that takes seven seconds is still running at the slot at 5 s.
        let slow = SlowSource("slow", clock: clock, takes: .seconds(7), rule: Self.everyFive)
        var run = await SamplerRun.start([slow], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged("slow", StandIn.coverage(Self.everyFive))])
        await clock.waitForSleepers(until: [5, 7])
        clock.advance(to: 5)
        await clock.waitForSleepers(until: [7, 10])
        clock.advance(to: 7)

        let gap = Sampler.gap(clock, 5, 10, .fellBehind)
        #expect(await run.next(2) == [run.sampled("slow", at: 0, value: 1), .missed("slow", gap)])
        #expect(Self.length(gap) == 5)
        await run.stop()
    }

    @Test func `slots that passed before a late wakeup are a gap as long as all of them`() async {
        var run = await SamplerRun.start([CountingSource("cpu", rule: Self.everyFive)])
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [5])
        // As if the Mac slept until 22 s: the slots at 5, 10 and 15 s passed, and the one at 20 s is read late.
        run.clock.advance(to: 22)

        let gap = Sampler.gap(run.clock, 5, 20, .notRunning)
        #expect(await run.next(2) == [.missed("cpu", gap), run.sampled("cpu", at: 22, value: 2)])
        #expect(Self.length(gap) == 15)
        await run.stop()
    }

    @Test func `a late wakeup's gap and a failed read's gap touch, and gaps with one reason merge`() async {
        let failing = ScriptedSource("disk", script: [nil, .readFailed, .readFailed, nil])
        var run = await SamplerRun.start([failing], watched: ["disk"])
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        // Slots 1 to 3 pass; the read for slot 4, made late, fails, and so does the read for slot 5.
        run.clock.advance(to: 4.5)
        #expect(await run.next(2) == [
            .missed("disk", Sampler.gap(run.clock, 1, 4, .notRunning)),
            .missed("disk", Sampler.gap(run.clock, 4, 4.5, .sourceFailed)),
        ])
        await run.clock.waitForSleepers(until: [5])
        run.clock.advance(to: 5)
        #expect(await run.next(1) == [.missed("disk", Sampler.gap(run.clock, 4.5, 5, .sourceFailed))])
        await run.untilFailed("disk", at: 5)
        run.clock.advance(to: 6)
        #expect(await run.next(1) == [.missed("disk", Sampler.gap(run.clock, 5, 6, .sourceFailed))])

        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [
            Sampler.gap(run.clock, 1, 4, .notRunning),
            Sampler.gap(run.clock, 4, 6, .sourceFailed),
        ])
        await run.stop()
    }
}
