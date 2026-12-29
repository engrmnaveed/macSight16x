// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// A Mac can list the processor's counter and never move it, as an M1 laptop does: it lists none for the memory or the
/// Neural Engine either. Such a counter says nothing of the power, so the part is not covered, and a Mac with no other
/// gives none at all (docs/engineering/vitals/component-power.md §5).
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerStandingStillTests {
    typealias Source = ComponentPowerSourceTests

    /// In the shape of that M1: a processor's counter above zero that stands still, no `ANE` and no `DRAM`, and other
    /// channels of the group, the GPU's among them, that move.
    static let still = PowerFixtures.others + [MadeUpChannel(name: "CPU Energy")]

    /// The reports of one look that waits all the time it may.
    static let wholeLook = 1 + ComponentPowerSource.glances

    @Test func `a Mac whose only counter stands still gives no power, and is found out by one look`() async {
        let reports = ScriptedReports(Self.still)
        let (source, line) = await Source.connected(reports)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(reports.asked.subscriptions == [["CPU Energy"]])
        #expect(reports.asked.reports == Self.wholeLook)
        await reports.untilHeld(0)

        // Nothing is read, and the source does not ask to be asked: the sampler does that once a minute.
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.first) }
        #expect(reports.asked.reports == Self.wholeLook)
        #expect(line.take().isEmpty)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `a counter that begins to move is found by the next look`() async throws {
        let reports = ScriptedReports(Self.still)
        let (source, _) = await Source.connected(reports)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        reports.change("CPU Energy") { $0.step = 50000 }
        #expect(await source.capabilities().coverage == [ComponentPowerMetric.cpu: .exact])
        _ = try await source.sample(context: Source.first)
        #expect(try await source.sample(context: Source.after(5)) == [Source.cpu: .known(10)])
    }

    /// The Neural Engine can be off, so its counter is taken as it is.
    @Test func `beside a part that counts, one that stands still is left out until it moves`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        for name in ["CPU Energy", "DRAM0", "DRAM1", "ANE0", "ANE1"] {
            reports.change(name) { $0.step = 0 }
        }
        let (source, line) = try await Source.begun(reports)
        #expect(await source.capabilities().coverage == [ComponentPowerMetric.neural: .exact])
        for _ in 0 ..< 14 {
            #expect(try await source.sample(context: Source.after(5)) == [Source.neural: .known(0)])
        }
        // That the others stand still is no trouble, and no reason to look again.
        #expect(line.take().isEmpty)
        #expect(reports.asked.subscriptions.count == 1)

        reports.replace(with: PowerFixtures.all)
        #expect(try await source.sample(context: Source.after(5)).count == 1)
        #expect(!line.take().capabilitiesChanged.isEmpty)
        #expect(await source.capabilities() == Source.every)
        _ = try await source.sample(context: Source.first)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
    }

    /// That it has counted once is enough for the run: a stop after that is a figure that did not come.
    @Test func `a counter that moved and then stands still stays covered, and is unknown`() async throws {
        let reports = ScriptedReports(PowerFixtures.others + PowerFixtures.cpu)
        let (source, line) = try await Source.begun(reports)
        reports.change("CPU Energy") { $0.step = 0 }
        for _ in 0 ..< 14 {
            #expect(try await source.sample(context: Source.after(5)) == [Source.cpu: Source.unknown])
        }
        #expect(line.take().isEmpty)
        await source.letGo()
        let before = reports.asked.reports
        #expect(await source.capabilities().coverage == [ComponentPowerMetric.cpu: .exact])
        #expect(reports.asked.reports == before + 1, "it is not waited for again")

        // A new run decides afresh.
        await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    /// The counters move every two seconds or so: a look goes on until they have, and no longer.
    @Test func `a look waits for the counter's first step and no longer`() async {
        let reports = ScriptedReports(Self.still)
        let pauses = Mutex(0)
        let source = ComponentPowerSource(subscribe: reports.subscribe, pause: {
            let count = pauses.withLock { count in
                count += 1
                return count
            }
            if count == 8 {
                reports.change("CPU Energy") { $0.value += 1 }
            }
        })
        #expect(await source.capabilities().coverage == [ComponentPowerMetric.cpu: .exact])
        #expect(pauses.withLock(\.self) == 8)
        #expect(reports.asked.reports == 1 + 8)
    }

    @Test func `a look that waits for a step ends once the source let go`() async {
        let reports = ScriptedReports(Self.still)
        let (pauses, paused) = AsyncStream.makeStream(of: Void.self)
        let (gate, held) = AsyncStream.makeStream(of: Void.self)
        let source = ComponentPowerSource(subscribe: reports.subscribe, pause: {
            paused.yield()
            for await _ in gate {}
        })
        let request = BackgroundCall { _ = await source.capabilities() }
        for await _ in pauses {
            break
        }
        await source.letGo()
        held.finish()
        await request.wait()
        #expect(reports.asked.reports == 1)
        await reports.untilHeld(0)
    }

    /// What the app is told of that Mac while someone looks: one answer, no reading and no gap.
    @Test func `in a sampler, a Mac whose counter stands still has one answer and no reading`() async {
        let reports = ScriptedReports(Self.still)
        let id = ComponentPowerMetric.source
        var run = await SamplerRun.start(
            [ComponentPowerSource(subscribe: reports.subscribe), CountingSource("cpu")], watched: [id, "cpu"]
        )
        var updates = await run.next(3)
        for second in 1 ... 12 {
            await run.clock.waitForSleepers(until: [Double(second)])
            run.clock.advance(to: Double(second))
            updates += await run.next(1)
        }
        await run.stop()
        let ofPower = updates.filter { update in
            switch update {
            case let .capabilitiesChanged(source, _), let .factsChanged(source), let .missed(source, _): source == id
            case let .sampled(sample): sample.source == id
            case .historyErased: false
            }
        }
        #expect(ofPower == [.capabilitiesChanged(id, .unavailable(.interfaceMissing))])
        #expect(reports.asked.subscriptions.count == 1)
    }

    @Test func `a part has moved when one of its counters has gone up`() {
        typealias Report = EnergyReportTests
        let channels = [Report.cpu(100), Report.neural(0, 0), Report.memory(0, 5), Report.memory(1, 5)]
        let before = EnergyReport(channels)
        let cases: [(later: [ReportedChannel], moved: Set<PowerComponent>)] = [
            (channels, []),
            ([Report.cpu(101), Report.neural(0, 0), Report.memory(0, 5), Report.memory(1, 6)], [.cpu, .memory]),
            ([Report.cpu(100), Report.neural(0, 1)], [.neural]),
            // Backwards, in another unit, gone, or not there before: nothing says that it counts.
            ([Report.cpu(99), Report.neural(0, 9, "uJ"), Report.memory(2, 9)], []),
            ([], []),
        ]
        for (later, moved) in cases {
            #expect(EnergyReport(later).moved(since: before) == moved, "\(later)")
        }
        #expect(before.moved(since: EnergyReport([])).isEmpty)
    }
}
