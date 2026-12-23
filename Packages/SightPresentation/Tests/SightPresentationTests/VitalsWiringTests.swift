// SPDX-License-Identifier: Apache-2.0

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

/// Where the vitals come from in demo mode (docs/decisions.md #41): demo mode makes no source, runs no sampler and
/// opens no store, and its "now" is the demo clock's; its history and per-process figures are what it is given
/// (docs/engineering/views.md §11). The live wiring is `VitalsWiringLiveTests`'s.
@Suite(.hangCeiling)
@MainActor
struct VitalsWiringTests {
    static let now = DemoScenario.sampleNow(in: .gmt)

    /// A demo session played to 10:02, as the app starts it, on the laptop or on another sample Mac.
    static func session(on mac: DemoMac = .laptop) -> DemoSession {
        let session = DemoSession(scenario: DemoScenario(now: now), mac: mac)
        session.start()
        return session
    }

    /// Demo mode's wiring, with a source factory, a process factory and a store session that count their calls.
    static func demoWiring(
        _ session: DemoSession,
        factory: CallCount,
        store: CallCount,
        processFactory: CallCount = CallCount(),
        history: (any VitalsHistoryProvider)? = nil,
        processes: (any ProcessUsageProvider)? = nil
    ) -> VitalsWiring {
        let clock = session.clock
        return VitalsWiring(
            demo: DemoVitalsInput(
                provider: session.vitals,
                now: { clock.now },
                history: history,
                processes: processes
            ),
            makeLiveSources: {
                factory.add()
                return []
            },
            makeLiveProcesses: {
                processFactory.add()
                return nil
            },
            storeSession: { _, _ in store.add() }
        )
    }

    // MARK: - Demo mode

    @Test func `demo mode makes no source, no process sampler and opens no store, started or stopped`() async {
        let factory = CallCount()
        let store = CallCount()
        let processFactory = CallCount()
        let wiring = Self.demoWiring(Self.session(), factory: factory, store: store, processFactory: processFactory)
        wiring.start()
        #expect(await wiring.stop(within: VitalsWiringLiveTests.untilEnded))
        wiring.start()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(factory.value == 0)
        #expect(store.value == 0)
        #expect(processFactory.value == 0)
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

    /// Demo mode's list of sources is its tables, complete from the start; without fixtures for history or processes,
    /// history is closed and there is no per-process provider.
    @Test func `demo mode's sources are its tables, its history closed and its processes none until given`() async {
        let session = Self.session()
        let wiring = Self.demoWiring(session, factory: CallCount(), store: CallCount())
        #expect(await wiring.sources() == Set(session.vitals.capabilities().keys))
        #expect(await wiring.sources().isSuperset(of: SystemPresence.overviewSources))
        #expect(await wiring.sources() == Set(VitalsWiring.liveSources().map(\.id)))
        #expect(wiring.processes == nil)
        if case .closed = wiring.history.current.state {} else {
            Issue.record("Demo mode without history fixtures has no history")
        }
    }

    @Test func `demo mode's history and processes are the ones it is given`() {
        let history = FixtureHistory()
        let processes = ScriptedProcesses()
        let wiring = Self.demoWiring(
            Self.session(),
            factory: CallCount(),
            store: CallCount(),
            history: history,
            processes: processes
        )
        #expect(wiring.processes as? ScriptedProcesses === processes)
        guard case let .open(store) = wiring.history.current.state else {
            Issue.record("Demo mode's history fixture is open")
            return
        }
        #expect(store as? FixtureHistory === history)
    }

    /// The meter at 10:02 is what `MeterDemoHourTests` pins, here through the app's own wiring and mapping.
    @Test func `in demo mode the meter at 10:02 lights one, two, four and no cells`() async {
        let wiring = Self.demoWiring(Self.session(), factory: CallCount(), store: CallCount())
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: wiring.isDemo, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let feed = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        _ = await feed.begin()
        #expect(presenter.picture == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
        #expect(display.shown.count == 1)
        #expect(display.shown.first?.label == GlanceStatusText.statusItemLabel(isDemo: true))
    }

    // MARK: - Places and sources

    @Test func `the database is in a folder named for the bundle identifier constant`() {
        let folder = URL(filePath: "/Application Support", directoryHint: .isDirectory)
        let location = VitalsWiring.storeLocation(inApplicationSupport: folder)
        #expect(location.deletingLastPathComponent().lastPathComponent == SightProduct.appBundleIdentifier)
        #expect(location.deletingLastPathComponent().deletingLastPathComponent() == folder)
        #expect(location.lastPathComponent == SightProduct.shortName + ".sqlite")
    }

    /// Their names alone are read here: asking one what it can tell would read this Mac.
    @Test func `live reads the twelve sources`() {
        let ids = VitalsWiring.liveSources().map(\.id)
        let expected: [MetricSourceID] = [
            MeterSources.cpu, MeterSources.memory, MeterSources.network, DiskSpaceMetrics.source,
            DiskIOMetrics.source, BatteryMetric.source, PowerMetric.source, GPUMetric.source, ThermalMetric.source,
            TemperatureMetric.source, FanMetric.source, ComponentPowerMetric.source,
        ]
        #expect(ids == expected)
    }

    /// The two whose first use might make macOS ask the person for something, or that decision #42 allows only while a
    /// view shows them, are left alone until then; the claim that opens them is System's alone.
    @Test func `the temperatures and the parts' power are used only while watched`() {
        let onlyWatched = VitalsWiring.liveSources().filter(\.isUsedOnlyWhileWatched).map(\.id)
        #expect(onlyWatched == [TemperatureMetric.source, ComponentPowerMetric.source])
    }
}
