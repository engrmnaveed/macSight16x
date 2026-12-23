// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// What a source is handed by `connect(_:)`: a new value for every run, dead once its run has ended, and never a
/// reason for the sampler to stay alive.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerConnectTests {
    typealias Asking = VitalsSamplerAskingTests

    @Test func `a source is connected before it is first asked, once for each run`() async throws {
        let battery = TableSource("battery")
        var run = await SamplerRun.start([battery], watched: ["battery"])
        #expect(await run.next(2).last == run.sampled("battery", at: 0, value: 1))
        #expect(await battery.received.count == 1)
        #expect(await battery.connectedBeforeAsked == [true])
        await run.clock.waitForSleepers(until: [1])
        // Later requests in the same run do not connect again: one the app asks for and one the source asks for,
        // each at the next second, since a source is asked at most once a second.
        let sampler = run.sampler
        let refreshed = BackgroundCall { await sampler.refreshCapabilities() }
        run.clock.advance(to: 1)
        await refreshed.wait()
        #expect(refreshed.hasReturned)
        #expect(await battery.asks == 2)
        try #require(await battery.received.first).capabilitiesChanged()
        await run.clock.waitForSleepers(until: [2])
        run.clock.advance(to: 2)
        await Asking.until(battery, askedTimes: 3)
        #expect(await battery.received.count == 1)
        await run.stop()
    }

    @Test func `a second run hands the source a new value, and the old one is dead`() async throws {
        let battery = TableSource("battery")
        var run = await SamplerRun.start([battery], watched: ["battery"])
        #expect(await run.next(2).last == run.sampled("battery", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        await run.stop()
        let first = try #require(await battery.received.first)

        run.start()
        #expect(await run.next(1) == [run.sampled("battery", at: 0, value: 1)])
        await run.clock.waitForSleepers(until: [1])
        #expect(await battery.received.count == 2)
        #expect(await battery.asks == 2)

        // The first run's value does nothing in the second run, however often it is called.
        for _ in 0 ..< 100 {
            first.capabilitiesChanged()
        }
        run.clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("battery", at: 1, value: 1)])
        await run.clock.waitForSleepers(until: [2])
        #expect(await battery.asks == 2)

        // The second run's value works.
        try #require(await battery.received.last).capabilitiesChanged()
        await Asking.until(battery, askedTimes: 3)
        await run.stop()
    }

    @Test func `a call made after the run has ended does nothing, then or in the next run`() async throws {
        let battery = TableSource("battery")
        var run = await SamplerRun.start([battery], watched: ["battery"])
        #expect(await run.next(2).last == run.sampled("battery", at: 0, value: 1))
        await run.clock.waitForSleepers(until: [1])
        await run.stop()
        #expect(await battery.asks == 1)

        let ended = try #require(await battery.received.first)
        ended.capabilitiesChanged()
        // The next run asks once because it starts, and not a second time for the call made between the runs.
        run.start()
        #expect(await run.next(1) == [run.sampled("battery", at: 0, value: 1)])
        await run.clock.waitForSleepers(until: [1])
        run.clock.advance(to: 1)
        #expect(await run.next(1) == [run.sampled("battery", at: 1, value: 1)])
        await run.clock.waitForSleepers(until: [2])
        #expect(await battery.asks == 2)
        await run.stop()
    }

    @Test func `a source that keeps what it was handed does not keep the sampler alive`() async throws {
        let battery = TableSource("battery")
        weak var released: VitalsSampler<ManualClock>?
        do {
            let run = await SamplerRun.start([battery], watched: ["battery"])
            released = run.sampler
            await Asking.until(battery, askedTimes: 1)
            await run.clock.waitForSleepers(until: [1])
            await run.stop()
        }
        // The source still holds the run's value, and can call it.
        let kept = try #require(await battery.received.first)
        kept.capabilitiesChanged()
        // The sampler goes when the last task that ran it has let go of it. Nothing says so, so this looks, for as long
        // as the test's time limit allows.
        while !Task.isCancelled, released != nil {
            await Task.yield()
        }
        #expect(released == nil)
    }
}
