// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// When the sampler asks a source again what it can tell: at the start without waiting for the others, at the
/// minute while the source is unavailable or failing, after a late wakeup, and when the source says so. Time is the
/// test's clock, moved by hand.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerAskingTests {
    typealias Sampler = VitalsSamplerTests

    /// Returns once a source has been asked for its capabilities this many times, or when the test is cancelled
    /// because its time is up, so a request that never comes fails the test and does not hang it.
    static func until(_ source: TableSource, askedTimes count: Int) async {
        while !Task.isCancelled, await source.asks < count {
            await Task.yield()
        }
    }

    /// Returns once the sampler has noted one more request to a source, to follow the one under way, or when the
    /// test is cancelled because its time is up.
    static func untilRemembered(_ source: MetricSourceID, by sampler: VitalsSampler<ManualClock>) async {
        while !Task.isCancelled, await !sampler.capabilityAsks.isRemembered(source) {
            await Task.yield()
        }
    }

    @Test func `a source that first answers unavailable is asked again at the minute, and read without a restart`(
    ) async {
        let battery = TableSource("battery", table: .unavailable(.hardwareAbsent))
        var run = await SamplerRun.start([battery], watched: ["battery"])
        #expect(await run.next(1) == [.capabilitiesChanged("battery", .unavailable(.hardwareAbsent))])
        // Nothing is read. The sampler sleeps until it is time to ask again.
        await run.clock.waitForSleepers(until: [60])
        #expect(await battery.asks == 1)

        // The battery appears half a minute in. Nothing tells the sampler; it finds out at the minute.
        run.clock.advance(to: 30)
        await battery.set(table: StandIn.coverage())
        #expect(await run.sampler.capabilities(of: "battery") == .unavailable(.hardwareAbsent))
        run.clock.advance(to: 60)
        #expect(await run.next(2) == [
            .capabilitiesChanged("battery", StandIn.coverage()),
            run.sampled("battery", at: 60, value: 1),
        ])
        #expect(await battery.asks == 2)
        #expect(await battery.reads == 1)
        await run.clock.waitForSleepers(until: [61])
        await run.stop()
    }

    @Test func `a source whose reads fail is asked again at the minute`() async {
        let power = TableSource("power")
        await power.setFailsReads(true)
        var run = await SamplerRun.start([power])
        #expect(await run.next(2) == [
            .capabilitiesChanged("power", StandIn.coverage()),
            .missed("power", Sampler.gap(run.clock, 0, 5, .sourceFailed)),
        ])
        for slot in stride(from: 5.0, through: 55.0, by: 5.0) {
            await run.clock.waitForSleepers(until: [slot])
            run.clock.advance(to: slot)
            #expect(await run.next(1) == [.missed("power", Sampler.gap(run.clock, slot, slot + 5, .sourceFailed))])
        }
        #expect(await power.asks == 1)

        await run.clock.waitForSleepers(until: [60])
        run.clock.advance(to: 60)
        await Self.until(power, askedTimes: 2)
        #expect(await run.next(1) == [.missed("power", Sampler.gap(run.clock, 60, 65, .sourceFailed))])
        await run.clock.waitForSleepers(until: [65])
        #expect(await power.asks == 2)
        await run.stop()
    }

    @Test func `a source that answers late holds up no other, and its table comes before its first reading`() async {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        await gpu.setAsks(from: 1, take: .seconds(3))
        var run = await SamplerRun.start([CountingSource("cpu"), gpu], watched: ["cpu", "gpu"], clock: clock)
        #expect(await run.next(2) == [
            .capabilitiesChanged(Sampler.cpu, StandIn.coverage()),
            run.sampled("cpu", at: 0, value: 1),
        ])
        // The other source is read on schedule while the first answer is awaited, and nothing is known of the slow
        // one: a subscriber can tell its answer has not arrived.
        for second in [1.0, 2.0] {
            await clock.waitForSleepers(until: [second, 3])
            clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }
        #expect(await run.sampler.capabilities(of: "gpu") == nil)
        #expect(await gpu.reads == 0)

        await clock.waitForSleepers(until: [3, 3])
        clock.advance(to: 3)
        let arrived = await run.next(3)
        let table = arrived.firstIndex(of: .capabilitiesChanged("gpu", StandIn.coverage()))
        let reading = arrived.firstIndex(of: run.sampled("gpu", at: 3, value: 1))
        #expect(arrived.contains(run.sampled("cpu", at: 3, value: 4)))
        #expect(table != nil && reading != nil)
        if let table, let reading {
            #expect(table < reading)
        }
        await run.stop()
    }

    @Test func `a source is first read the moment it has answered, and then on the run's grid`() async {
        let clock = ManualClock()
        let disk = TableSource("disk", clock: clock)
        await disk.setAsks(from: 1, take: .milliseconds(250))
        var run = await SamplerRun.start([disk], watched: ["disk"], clock: clock)
        // Nothing can be read until the source has answered, a quarter of a second in.
        await clock.waitForSleepers(until: [0.25, 3600])
        clock.advance(to: 0.25)
        // The answer counts from the run's start, so the first read is not put off to the next whole second.
        #expect(await run.next(2) == [
            .capabilitiesChanged("disk", StandIn.coverage()),
            run.sampled("disk", at: 0.25, value: 1),
        ])
        await clock.waitForSleepers(until: [1])
        clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("disk", at: 1, value: 1)])
        await run.stop()
    }

    @Test func `a source that does not answer holds up no other source, and stopping cancels its request`() async {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        await gpu.setAsks(from: 1, take: .seconds(1_000_000))
        var run = await SamplerRun.start([gpu, CountingSource("cpu")], watched: ["cpu", "gpu"], clock: clock)
        #expect(await run.next(2).last == run.sampled("cpu", at: 0, value: 1))
        for second in [1.0, 2.0, 3.0] {
            await clock.waitForSleepers(until: [second, 1_000_000])
            clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("cpu", at: second, value: second + 1)])
        }
        #expect(await gpu.reads == 0)
        // The request is cancelled with the run.
        await run.stop()
    }

    @Test func `a source that asks from inside every request is asked once a second, and the sampler sleeps between`(
    ) async {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        await gpu.setSaysChangedWhenAsked(true)
        var run = await SamplerRun.start([gpu], watched: ["gpu"], clock: clock)
        #expect(await run.next(2).last == run.sampled("gpu", at: 0, value: 1))
        for second in 1 ... 5 {
            // Each request asks for another, which waits for the next second: the clock stands still, and so do the
            // requests.
            await clock.waitForSleepers(until: [Double(second)])
            #expect(await gpu.asks == second)
            clock.advance(to: Double(second))
            #expect(await run.next(1) == [run.sampled("gpu", at: Double(second), value: 1)])
            await Self.until(gpu, askedTimes: second + 1)
        }
        await clock.waitForSleepers(until: [6])
        #expect(await gpu.asks == 6)
        await run.stop()
    }

    @Test func `a wakeup more than five seconds late asks every source again, and a smaller delay does not`() async {
        let cpu = TableSource("cpu")
        let memory = TableSource("memory")
        var run = await SamplerRun.start([cpu, memory], watched: ["cpu", "memory"])
        _ = await run.next(4)
        await run.clock.waitForSleepers(until: [1])

        // Three and a half seconds late: slots are missed, and nobody is asked.
        run.clock.advance(to: 4.5)
        _ = await run.next(4)
        await run.clock.waitForSleepers(until: [5])
        #expect(await cpu.asks == 1)
        #expect(await memory.asks == 1)

        // Six seconds late, as after a sleep: every source is asked what it can tell now.
        run.clock.advance(to: 11)
        await Self.until(cpu, askedTimes: 2)
        await Self.until(memory, askedTimes: 2)
        _ = await run.next(4)
        await run.clock.waitForSleepers(until: [12])
        #expect(await cpu.asks == 2)
        #expect(await memory.asks == 2)
        await run.stop()
    }

    @Test func `a thousand calls to say capabilities changed make one request, and during a request one more`(
    ) async throws {
        let clock = ManualClock()
        let battery = TableSource("battery", clock: clock)
        var run = await SamplerRun.start([battery], watched: ["battery"], clock: clock)
        #expect(await run.next(2).last == run.sampled("battery", at: 0, value: 1))
        await clock.waitForSleepers(until: [1])
        let requests = try #require(await battery.received.first)
        #expect(await battery.received.count == 1)

        // Every request from now on takes ten seconds, so the test decides what is called while one is under way.
        await battery.setAsks(from: 2, take: .seconds(10))
        for _ in 0 ..< 1000 {
            requests.capabilitiesChanged()
        }
        // The source was asked in this second already, so the request waits for the next, and the sampler sleeps.
        await clock.waitForSleepers(until: [1])
        #expect(await battery.asks == 1)
        clock.advance(to: 1)
        await Self.until(battery, askedTimes: 2)
        #expect(await run.next(1) == [run.sampled("battery", at: 1, value: 1)])
        // A thousand more while it is under way leave one more request remembered, and only one. They come while
        // the sampler keeps the line quiet, so it takes them at the next second.
        for _ in 0 ..< 1000 {
            requests.capabilitiesChanged()
        }
        for second in stride(from: 2.0, through: 10.0, by: 1.0) {
            await clock.waitForSleepers(until: [second, 11])
            clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("battery", at: second, value: 1)])
            if second == 2 {
                await Self.untilRemembered("battery", by: run.sampler)
            }
        }
        #expect(await battery.asks == 2)

        // The request ends at eleven seconds, and the one that was remembered follows it.
        await clock.waitForSleepers(until: [11, 11])
        clock.advance(to: 11)
        await Self.until(battery, askedTimes: 3)
        #expect(await run.next(1) == [run.sampled("battery", at: 11, value: 1)])
        await clock.waitForSleepers(until: [12, 21])
        // Nothing was called during that one, so nothing follows it.
        #expect(await run.sampler.capabilityAsks.isRemembered("battery") == false)
        for second in stride(from: 12.0, through: 20.0, by: 1.0) {
            await clock.waitForSleepers(until: [second, 21])
            clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("battery", at: second, value: 1)])
        }
        await clock.waitForSleepers(until: [21, 21])
        clock.advance(to: 21)
        #expect(await run.next(1) == [run.sampled("battery", at: 21, value: 1)])
        await clock.waitForSleepers(until: [22])
        #expect(await battery.asks == 3)
        await run.stop()
    }
}
