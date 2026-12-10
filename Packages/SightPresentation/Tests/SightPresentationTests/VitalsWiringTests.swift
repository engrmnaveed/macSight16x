// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Synchronization
import Testing

/// Counts calls made from any task.
final class CallCount: Sendable {
    private let count = Mutex(0)

    var value: Int {
        count.withLock { $0 }
    }

    func add() {
        count.withLock { $0 += 1 }
    }
}

/// A value written from any task.
final class Written<Value: Sendable>: Sendable {
    private let stored = Mutex<Value?>(nil)

    var value: Value? {
        stored.withLock { $0 }
    }

    func set(_ value: Value) {
        stored.withLock { $0 = value }
    }
}

/// Where the vitals come from, live and in demo mode (docs/decisions.md #41): demo mode makes no source, runs no
/// sampler and opens no store, and its "now" is the demo clock's.
@MainActor
struct VitalsWiringTests {
    static let now = DemoScenario.sampleNow(in: .gmt)

    /// A demo session played to 10:02, as the app starts it.
    static func session() -> DemoSession {
        let session = DemoSession(scenario: DemoScenario(now: now))
        session.start()
        return session
    }

    /// Demo mode's wiring, with a source factory and a store session that count their calls.
    static func demoWiring(_ session: DemoSession, factory: CallCount, store: CallCount) -> VitalsWiring {
        let clock = session.clock
        return VitalsWiring(
            demo: DemoVitalsInput(provider: session.vitals, now: { clock.now }),
            makeLiveSources: {
                factory.add()
                return []
            },
            storeSession: { _ in store.add() }
        )
    }

    // MARK: - Demo mode

    @Test func `demo mode makes no source and opens no store, started or stopped`() async {
        let factory = CallCount()
        let store = CallCount()
        let wiring = Self.demoWiring(Self.session(), factory: factory, store: store)
        wiring.start()
        #expect(await wiring.stop(within: .seconds(30)))
        wiring.start()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(factory.value == 0)
        #expect(store.value == 0)
        #expect(wiring.isDemo)
    }

    @Test func `demo mode's provider is the session's`() async throws {
        let session = Self.session()
        let wiring = Self.demoWiring(session, factory: CallCount(), store: CallCount())
        #expect(wiring.provider is DemoVitalsProvider)
        #expect(!(wiring.provider is VitalsSampler<ContinuousClock>))
        let usage = MetricID(CPUMetric.usage)
        let point = try #require(await wiring.provider.latest(of: usage))
        #expect(await point == (session.vitals.latest(of: usage)))
        #expect(point.time == Self.now)
    }

    @Test func `demo mode's now is the demo clock's, and does not follow the wall clock`() async {
        let session = Self.session()
        let wiring = Self.demoWiring(session, factory: CallCount(), store: CallCount())
        #expect(wiring.now() == Self.now)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(wiring.now() == Self.now)
        session.clock.advance(to: Self.now.addingTimeInterval(90))
        #expect(wiring.now() == Self.now.addingTimeInterval(90))
    }

    /// The meter at 10:02 is what `MeterDemoHourTests` pins, here through the app's own wiring and mapping.
    @Test func `in demo mode the meter at 10:02 lights one, two, four and no cells`() async {
        let wiring = Self.demoWiring(Self.session(), factory: CallCount(), store: CallCount())
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: wiring.isDemo, increasedContrast: false)
        let feed = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter)
        _ = await feed.begin()
        #expect(presenter.picture == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
        #expect(display.shown.count == 1)
        #expect(display.shown.first?.label == GlanceStatusText.statusItemLabel(isDemo: true))
    }

    // MARK: - Live

    /// A live wiring over stand-in sources, whose store session reports the provider it was given and whether it ran
    /// off the main thread, then waits to be cancelled.
    static func liveWiring(
        factory: CallCount,
        store: CallCount,
        offMain: Written<Bool>? = nil,
        given: Written<any VitalsProvider>? = nil
    ) -> VitalsWiring {
        VitalsWiring(
            demo: nil,
            makeLiveSources: {
                factory.add()
                return [StandInSource(id: MeterSources.cpu)]
            },
            storeSession: { provider in
                offMain?.set(pthread_main_np() == 0)
                given?.set(provider)
                store.add()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(10))
                }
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

    @Test func `live, now is the Mac's clock`() {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        let before = Date.now
        let now = wiring.now()
        #expect(now >= before && now <= Date.now)
    }

    /// A store that cannot be opened says so and returns: the meter goes on without history.
    @Test func `live, a store that does not open leaves the sampler running`() async {
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [StandInSource(id: MeterSources.cpu)] },
            storeSession: { _ in }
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
        #expect(await wiring.stop(within: .seconds(30)))
    }

    /// Quitting cannot be held up by a store that does not return. The store here returns only when the test lets it,
    /// after `stop` has answered, so the answer proves that `stop` gave up; no reading of the clock is compared with
    /// a bound, which a busy machine would break.
    @Test(.timeLimit(.minutes(1))) func `stopping gives up waiting after its limit`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            storeSession: { _ in
                // Does not answer cancellation, as a write that does not return would: the wait it awaits is a task
                // of its own, which the store's cancellation does not reach.
                await Task.detached { for await _ in held {} }.value
            }
        )
        wiring.start()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
    }

    // MARK: - Places and sources

    @Test func `the database is in a folder named for the bundle identifier constant`() {
        let folder = URL(filePath: "/Application Support", directoryHint: .isDirectory)
        let location = VitalsWiring.storeLocation(inApplicationSupport: folder)
        #expect(location.deletingLastPathComponent().lastPathComponent == SightProduct.appBundleIdentifier)
        #expect(location.deletingLastPathComponent().deletingLastPathComponent() == folder)
        #expect(location.lastPathComponent == SightProduct.shortName + ".sqlite")
    }

    @Test func `live reads the seven sources`() {
        let ids = VitalsWiring.liveSources().map(\.id)
        let expected: [MetricSourceID] = [
            MeterSources.cpu, MeterSources.memory, MeterSources.network, DiskSpaceMetrics.source,
            DiskIOMetrics.source, BatteryMetric.source, PowerMetric.source,
        ]
        #expect(ids == expected)
    }
}
