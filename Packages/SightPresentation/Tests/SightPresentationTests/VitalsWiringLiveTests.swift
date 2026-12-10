// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// The live wiring (docs/engineering/views.md §10): the sampler, the per-process sampler and the history store run
/// while the app does, history is published as the store opens and closes, and quitting waits for them for a bounded
/// time. Nothing here reads this Mac: the sources and the per-process sampler are stood in for.
@MainActor
struct VitalsWiringLiveTests {
    // MARK: - Live

    /// A stand-in for the live per-process sampler: a scripted provider, and a loop that counts its runs and waits to
    /// be cancelled.
    static func standInProcesses(
        _ processes: ScriptedProcesses = ScriptedProcesses(),
        runs: CallCount = CallCount()
    ) -> LiveProcesses {
        LiveProcesses(provider: processes, run: {
            runs.add()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
            }
        })
    }

    /// A live wiring over stand-in sources and a stand-in per-process sampler, whose store session reports the
    /// provider it was given and whether it ran off the main thread, publishes `opened` if given, then waits to be
    /// cancelled.
    static func liveWiring(
        factory: CallCount,
        store: CallCount,
        offMain: Written<Bool>? = nil,
        given: Written<any VitalsProvider>? = nil,
        processes: LiveProcesses? = VitalsWiringLiveTests.standInProcesses(),
        opened: (any VitalsHistoryProvider)? = nil
    ) -> VitalsWiring {
        VitalsWiring(
            demo: nil,
            makeLiveSources: {
                factory.add()
                return [StandInSource(id: MeterSources.cpu)]
            },
            makeLiveProcesses: { processes },
            storeSession: { provider, history in
                offMain?.set(pthread_main_np() == 0)
                given?.set(provider)
                store.add()
                if let opened {
                    history.open(opened)
                }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(10))
                }
                history.close()
            }
        )
    }

    @Test func `live, the sources are made once and the store is opened once it starts, off the main thread`() async {
        let factory = CallCount()
        let store = CallCount()
        let offMain = Written<Bool>()
        let given = Written<any VitalsProvider>()
        let wiring = Self.liveWiring(factory: factory, store: store, offMain: offMain, given: given)
        #expect(factory.value == 1)
        #expect(store.value == 0)
        #expect(!wiring.isDemo)
        #expect(wiring.provider is VitalsSampler<ContinuousClock>)
        wiring.start()
        wiring.start()
        while store.value == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(offMain.value == true)
        let sampler = wiring.provider as? VitalsSampler<ContinuousClock>
        let fed = given.value as? VitalsSampler<ContinuousClock>
        #expect(sampler != nil && sampler === fed)
        #expect(await wiring.stop(within: .seconds(30)))
        #expect(factory.value == 1)
        #expect(store.value == 1)
    }

    @Test func `live, the sampler runs once started and stops with the wiring`() async {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        wiring.start()
        var answered = false
        for _ in 0 ..< 3000 where !answered {
            answered = await wiring.provider.capabilities(of: MeterSources.cpu) != nil
            if !answered {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(answered)
        #expect(await wiring.stop(within: .seconds(30)))
    }

    @Test func `live, the per-process sampler runs once started and stops with the wiring`() async {
        let runs = CallCount()
        let processes = ScriptedProcesses()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(processes, runs: runs)
        )
        #expect(wiring.processes as? ScriptedProcesses === processes)
        #expect(runs.value == 0)
        wiring.start()
        wiring.start()
        while runs.value == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(await wiring.stop(within: .seconds(30)))
        #expect(runs.value == 1)
    }

    @Test func `live, the list of sources is the sources made, before any has answered`() async {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        #expect(await wiring.sources() == [MeterSources.cpu])
        #expect(await wiring.provider.capabilities().isEmpty)
    }

    /// History is opening until the store session puts the store in it, and closed once the session has ended.
    @Test func `live, history opens with the store and closes with it`() async {
        let store = FixtureHistory()
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount(), opened: store)
        guard case .opening = wiring.history.current.state else {
            Issue.record("History is opening before the store session runs")
            return
        }
        wiring.start()
        var opened = false
        for _ in 0 ..< 3000 where !opened {
            if case .open = wiring.history.current.state {
                opened = true
            } else {
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        #expect(opened)
        #expect(await wiring.stop(within: .seconds(30)))
        guard case .closed = wiring.history.current.state else {
            Issue.record("History is closed once the store session has ended")
            return
        }
    }

    /// A store session that returns without opening the store, as one that could not open it does: history is closed,
    /// so a chart says it could not be opened rather than waiting.
    @Test func `live, a store that does not open closes history and leaves the sampler running`() async {
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [StandInSource(id: MeterSources.cpu)] },
            makeLiveProcesses: { nil },
            storeSession: { _, _ in }
        )
        wiring.start()
        var answered = false
        for _ in 0 ..< 3000 where !answered {
            answered = await wiring.provider.capabilities(of: MeterSources.cpu) != nil
            if !answered {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(answered)
        var closed = false
        for _ in 0 ..< 3000 where !closed {
            if case .closed = wiring.history.current.state {
                closed = true
            } else {
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        #expect(closed)
        #expect(await wiring.stop(within: .seconds(30)))
    }

    @Test func `live, now is the Mac's clock`() {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        let before = Date.now
        let now = wiring.now()
        #expect(now >= before && now <= Date.now)
    }

    /// Quitting cannot be held up by a store that does not return. The store here returns only when the test lets it,
    /// after `stop` has answered, so the answer proves that `stop` gave up; no reading of the clock is compared with
    /// a bound, which a busy machine would break.
    @Test(.timeLimit(.minutes(1))) func `stopping gives up waiting after its limit`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: { Self.standInProcesses() },
            storeSession: { _, _ in
                // Does not answer cancellation, as a write that does not return would: the wait it awaits is a task
                // of its own, which the store's cancellation does not reach.
                await Task.detached { for await _ in held {} }.value
            }
        )
        wiring.start()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
    }

    /// Nor by a per-process pass that does not return.
    @Test(.timeLimit(.minutes(1))) func `stopping gives up on a per-process sampler that does not end`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: {
                LiveProcesses(provider: ScriptedProcesses(), run: {
                    await Task.detached { for await _ in held {} }.value
                })
            },
            storeSession: { _, _ in }
        )
        wiring.start()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
    }

    // MARK: - History handle

    @Test func `the history handle counts each change, and closing twice is one change`() {
        let handle = VitalsHistoryHandle()
        #expect(handle.current.generation == 0)
        handle.open(FixtureHistory())
        #expect(handle.current.generation == 1)
        handle.close()
        handle.close()
        #expect(handle.current.generation == 2)
        guard case .closed = handle.current.state else {
            Issue.record("The handle is closed")
            return
        }
    }
}
