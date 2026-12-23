// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// A read a source asks for can land inside a gap already published. The rule (docs/engineering/architecture.md
/// §6.3): a gap ends where the next read was due when it was recorded; a read that comes sooner ends it there, and
/// the gap already published is not rewritten. These pin the three cases the review of part (c) found.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerExtraReadGapTests {
    static func gap(_ clock: ManualClock, _ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap {
        VitalsSamplerTests.gap(clock, from, to, reason)
    }

    @Test func `case A: a read asked for after a failed slot lands in the slot's gap, which stands as published`(
    ) async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        await disk.setFailsReads(true)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2) == [
            .capabilitiesChanged("disk", StandIn.coverage()),
            .missed("disk", Self.gap(clock, 0, 5, .sourceFailed)),
        ])
        await clock.waitForSleepers(until: [5])
        await disk.setFailsReads(false)
        clock.advance(to: 2.3)
        try #require(await disk.received.first).readSoon()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("disk", at: 3, value: 1)])
        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [Self.gap(clock, 0, 5, .sourceFailed)])
        #expect(await run.sampler.points(of: StandIn.metric, since: .distantPast).map(\.time) == [clock.date(3)])
        await run.stop()
    }

    @Test func `case B: a read asked for after a failed extra read lands in that read's gap, which stands as published`(
    ) async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])
        let requests = try #require(await disk.received.first)

        // The extra read at 3 s fails: its gap covers the rest of its slot, to 5 s.
        await disk.setFailsReads(true)
        clock.advance(to: 2.3)
        requests.readSoon()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(1) == [.missed("disk", Self.gap(clock, 3, 5, .sourceFailed))])

        // The next one, at 4 s, works.
        await disk.setFailsReads(false)
        clock.advance(to: 3.5)
        requests.readSoon()
        await clock.waitForSleepers(until: [4])
        clock.advance(to: 4)
        #expect(await run.next(1) == [run.sampled("disk", at: 4, value: 1)])
        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [Self.gap(clock, 3, 5, .sourceFailed)])
        await run.stop()
    }

    @Test func `case C: a read asked for after a slow extra read overran a slot lands in the skipped slot's gap`(
    ) async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])
        let requests = try #require(await disk.received.first)

        // The extra read at 3 s takes until 5.5 s, so the slot at 5 s is skipped: a gap to the next slot, 10 s.
        await disk.setReads(take: .milliseconds(2500))
        clock.advance(to: 2.3)
        requests.readSoon()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        await clock.waitForSleepers(until: [5, 5.5])
        clock.advance(to: 5)
        await clock.waitForSleepers(until: [5.5, 10])
        clock.advance(to: 5.5)
        #expect(await run.next(2) == [
            run.sampled("disk", at: 3, value: 1),
            .missed("disk", Self.gap(clock, 5, 10, .fellBehind)),
        ])

        // A read asked for at 6.2 s is made at 7 s, inside that gap.
        await disk.setReads(take: nil)
        clock.advance(to: 6.2)
        requests.readSoon()
        await clock.waitForSleepers(until: [7])
        clock.advance(to: 7)
        #expect(await run.next(1) == [run.sampled("disk", at: 7, value: 1)])
        #expect(await run.sampler.gaps(of: "disk", since: .distantPast) == [Self.gap(clock, 5, 10, .fellBehind)])
        await run.stop()
    }
}
