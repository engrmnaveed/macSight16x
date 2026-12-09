// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// A source asks for a read when something it watches has changed (`SourceRequests.readSoon()`). Time is the test's
/// clock, moved by hand; the calls are made from many threads at once, as notification handlers would make them.
@Suite(.timeLimit(.minutes(1)))
struct VitalsSamplerReadSoonTests {
    /// Makes `calls` calls from four threads at once, and returns when all have been made.
    static func storm(_ requests: SourceRequests, calls: Int) async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    for _ in 0 ..< calls / 4 {
                        requests.readSoon()
                    }
                }
            }
        }
    }

    @Test func `a read asked for is made at the next whole second, and the source's own slots stay where they were`(
    ) async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        // Nobody watches it: its own reads are every five seconds.
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])

        clock.advance(to: 2.3)
        try #require(await disk.received.first).readSoon()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(1) == [run.sampled("disk", at: 3, value: 1)])
        // At that pass the sampler also looked for more notes, found none, and armed the line again: it sleeps until
        // the source's own slot.
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 5)
        #expect(await run.next(1) == [run.sampled("disk", at: 5, value: 1)])
        #expect(await disk.reads == 3)
        await run.stop()
    }

    @Test func `a storm of calls is read once a second, and wakes the sampler at most once a second`() async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])
        let requests = try #require(await disk.received.first)
        let sleepsBefore = clock.sleeps
        let arrivalsBefore = await run.sampler.arrivalsServed
        let takesBefore = await run.sampler.requestTakes

        // Ten thousand calls in every second for twenty seconds. The sampler sleeps until the next whole second
        // each time, and reads once then: on the source's own slots too, which are one read each, not two.
        for second in 1 ... 20 {
            await Self.storm(requests, calls: 10000)
            await clock.waitForSleepers(until: [Double(second)])
            clock.advance(to: Double(second))
            #expect(await run.next(1) == [run.sampled("disk", at: Double(second), value: 1)])
        }
        #expect(await disk.reads == 21)
        // The first call woke the sampler at once. From then on it took the notes at each whole second's pass and
        // slept in between, and at most one more arrival came, if the first took a whole burst: at most one wakeup
        // a second, and one or two to begin with.
        #expect(await run.sampler.arrivalsServed - arrivalsBefore <= 2)
        #expect(await run.sampler.requestTakes - takesBefore <= 21)
        #expect(clock.sleeps - sleepsBefore <= 22)
        await run.stop()
    }

    @Test func `notes are taken at most once a second, and a call in a second that had a take waits for the next`(
    ) async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])
        let requests = try #require(await disk.received.first)

        // A call at half a second is taken at once; the pass at one second reads, finds no more notes and arms the
        // line again.
        clock.advance(to: 0.5)
        requests.readSoon()
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("disk", at: 1, value: 1)])
        await clock.waitForSleepers(until: [5])
        #expect(await run.sampler.requestTakes == 2)

        // A call later in that second wakes the sampler, which leaves it for the pass at the next second.
        clock.advance(to: 1.5)
        requests.readSoon()
        while !Task.isCancelled, await run.sampler.arrivalsServed < 2 {
            await Task.yield()
        }
        #expect(await run.sampler.requestTakes == 2)
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        #expect(await run.next(1) == [run.sampled("disk", at: 2, value: 1)])
        #expect(await run.sampler.requestTakes == 3)
        await run.stop()
    }

    @Test func `a source watched every second is read no more often for a storm`() async throws {
        let clock = ManualClock()
        let cpu = TableSource("cpu", clock: clock)
        var run = await SamplerRun.start([cpu], watched: ["cpu"], clock: clock)
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        await clock.waitForSleepers(until: [1])
        let requests = try #require(await cpu.received.first)
        let sleepsBefore = clock.sleeps
        for second in 1 ... 10 {
            await Self.storm(requests, calls: 10000)
            await clock.waitForSleepers(until: [Double(second)])
            clock.advance(to: Double(second))
            #expect(await run.next(1) == [run.sampled("cpu", at: Double(second), value: 1)])
        }
        #expect(await cpu.reads == 11)
        #expect(clock.sleeps - sleepsBefore <= 11)
        await run.stop()
    }

    @Test func `a read asked of a source that is not read now is not made, and the line is armed again`() async throws {
        let clock = ManualClock()
        let battery = TableSource("battery", table: .unavailable(.hardwareAbsent), clock: clock)
        var run = await SamplerRun.start([battery], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged("battery", .unavailable(.hardwareAbsent))])
        await clock.waitForSleepers(until: [60])

        clock.advance(to: 1.5)
        try #require(await battery.received.first).readSoon()
        // The sampler wakes once, at the next second, finds no more notes, and sleeps until the minute.
        await clock.waitForSleepers(until: [2])
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [60])
        #expect(await battery.reads == 0)
        // Armed again: a later call is served as the first was.
        try #require(await battery.received.first).readSoon()
        await clock.waitForSleepers(until: [3])
        #expect(await battery.reads == 0)
        await run.stop()
    }

    @Test func `an extra read that fails is a gap to the source's next slot`() async throws {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        var run = await SamplerRun.start([disk], clock: clock)
        #expect(await run.next(2).last == run.sampled("disk", at: 0, value: 1))
        await clock.waitForSleepers(until: [5])
        await disk.setFailsReads(true)
        clock.advance(to: 2.3)
        try #require(await disk.received.first).readSoon()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        #expect(await run.next(1) == [.missed("disk", VitalsSamplerTests.gap(clock, 3, 5, .sourceFailed))])
        await run.stop()
    }
}
