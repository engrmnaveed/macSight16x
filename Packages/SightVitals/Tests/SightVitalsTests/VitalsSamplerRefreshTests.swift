// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The refresh calls: each request is one of the run's, so the limits on requests hold whoever asks, each answer is
/// applied as it comes, and a call returns when its requests have been answered or the run has stopped. Requests
/// are held with gates or the test's clock, never with real time.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerRefreshTests {
    typealias Asking = VitalsSamplerAskingTests

    static let wider = SourceCapabilities(coverage: [StandIn.value: .exact, StandIn.other: .exact])

    @Test func `a refresh applies each answer as it comes, and a source that does not answer holds back no other`(
    ) async {
        let cpu = TableSource("cpu")
        let gpu = TableSource("gpu")
        var run = await SamplerRun.start([cpu, gpu], watched: ["cpu", "gpu"])
        _ = await run.next(4)
        await run.clock.waitForSleepers(until: [1])

        // From now on the gpu does not answer, and what the cpu can tell has changed.
        await gpu.setAsksHeld(from: 2)
        await cpu.set(table: Self.wider)
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities() }
        run.clock.advance(to: 1)
        // The cpu's new table is applied as soon as it comes, while the call still waits for the gpu.
        await Asking.until(gpu, askedTimes: 2)
        let atOne = await run.next(3)
        #expect(atOne.contains(.capabilitiesChanged("cpu", Self.wider)))
        #expect(await run.sampler.capabilities(of: "cpu") == Self.wider)
        #expect(!refresh.hasReturned)

        // Once the gpu answers, the call returns.
        await gpu.releaseAsks()
        await refresh.wait()
        #expect(refresh.hasReturned)
        await run.stop()
    }

    @Test func `a refresh returns once the run is stopped, though its request has not ended`() async {
        let gpu = TableSource("gpu")
        var run = await SamplerRun.start([gpu], watched: ["gpu"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [1])
        await gpu.setAsksHeld(from: 2)
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "gpu") }
        run.clock.advance(to: 1)
        await Asking.until(gpu, askedTimes: 2)

        // The run is cancelled while the request is held, as a call that never returns would hold it. The call
        // returns at once; the run itself ends only once the request returns, since a request has no deadline yet.
        run.task.cancel()
        await refresh.wait()
        #expect(refresh.hasReturned)
        await gpu.releaseAsks()
        await run.stop()
    }

    @Test func `an answer that comes after the run was stopped is neither applied nor published`() async {
        let gpu = TableSource("gpu")
        var run = await SamplerRun.start([gpu], watched: ["gpu"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [1])
        // The next request will answer that the source cannot be read, but only once the run has been stopped.
        await gpu.set(table: .unavailable(.interfaceMissing))
        await gpu.setAsksHeld(from: 2)
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "gpu") }
        run.clock.advance(to: 1)
        await Asking.until(gpu, askedTimes: 2)
        run.task.cancel()
        await refresh.wait()
        #expect(refresh.hasReturned)
        await gpu.releaseAsks()
        await run.stop()

        #expect(await run.sampler.capabilities(of: "gpu") == StandIn.coverage())
        #expect(await run.sampler.latestSample(of: "gpu") != nil)
    }

    @Test func `five refreshes during the run's own request make one more request, never two at once`() async {
        let clock = ManualClock()
        let gpu = TableSource("gpu", clock: clock)
        await gpu.setAsks(from: 1, take: .milliseconds(500))
        var run = await SamplerRun.start([gpu], watched: ["gpu"], clock: clock)
        await Asking.until(gpu, askedTimes: 1)
        let sampler = run.sampler
        let refreshes = (0 ..< 5).map { _ in BackgroundCall { await sampler.refreshCapabilities(of: "gpu") } }
        while !Task.isCancelled, await run.sampler.answerWaiters.count < 5 {
            await Task.yield()
        }

        // The run's own request ends at half a second. The five calls wait for the one that follows it, which
        // starts at the next second.
        await clock.waitForSleepers(until: [0.5, 3600])
        clock.advance(to: 0.5)
        #expect(await run.next(2) == [
            .capabilitiesChanged("gpu", StandIn.coverage()),
            run.sampled("gpu", at: 0.5, value: 1),
        ])
        await clock.waitForSleepers(until: [1])
        #expect(await gpu.asks == 1)
        clock.advance(to: 1)
        await Asking.until(gpu, askedTimes: 2)
        await clock.waitForSleepers(until: [1.5, 2])
        clock.advance(to: 1.5)
        for refresh in refreshes {
            await refresh.wait()
            #expect(refresh.hasReturned)
        }
        #expect(await gpu.asks == 2)
        #expect(await gpu.mostAsksUnderWay == 1)
        await run.stop()
    }

    @Test func `a refresh while a request is under way is answered by the one that follows it`() async {
        let clock = ManualClock()
        var run = await SamplerRun.start([SlowStartSource("gpu", clock: clock)], watched: ["gpu"], clock: clock)
        // The run's first request is answered at two seconds, and wrongly: unavailable. Until then there is nothing
        // to read.
        await clock.waitForSleepers(until: [2, 3600])
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "gpu") }
        await Asking.untilRemembered("gpu", by: run.sampler)

        // The first answer is applied when it comes, and the request asked for meanwhile follows it at once: its
        // answer is the one that stands, and the source is read.
        clock.advance(to: 2)
        #expect(await run.next(3) == [
            .capabilitiesChanged("gpu", .unavailable(.interfaceMissing)),
            .capabilitiesChanged("gpu", StandIn.coverage()),
            run.sampled("gpu", at: 2, value: 1),
        ])
        await refresh.wait()
        #expect(refresh.hasReturned)
        await run.stop()
    }

    @Test func `outside a run a refresh asks nothing and returns at once`() async {
        let gpu = TableSource("gpu")
        let sampler = VitalsSampler(sources: [gpu], clock: ManualClock())
        await sampler.refreshCapabilities()
        await sampler.refreshCapabilities(of: "gpu")
        #expect(await gpu.asks == 0)
        #expect(await sampler.capabilities(of: "gpu") == nil)
    }
}
