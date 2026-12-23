// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// When the component power source makes a subscription, when it drops one, and what it answers without one.
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerSubscriptionTests {
    typealias Source = ComponentPowerSourceTests

    // MARK: - Reads that fail

    @Test func `a read without a report has failed, and the source is asked again and subscribes anew`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        reports.setMakesReports(false)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }
        #expect(line.take().capabilitiesChanged == [ComponentPowerMetric.source])
        await reports.untilHeld(0)

        // Without a subscription a read asks for nothing, and does not ask to be asked again.
        let asked = reports.asked
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }
        #expect(reports.asked.reports == asked.reports && reports.asked.groups == asked.groups)
        #expect(line.take().isEmpty)

        reports.setMakesReports(true)
        #expect(await source.capabilities() == Source.every)
        #expect(reports.asked.subscriptions.count == 2)
        #expect(try await source.sample(context: Source.first) == Source.allUnknown)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
    }

    @Test func `a part whose counter goes stays covered and is unknown, and the others go on`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        for name in ["ANE0", "ANE1"] {
            reports.change(name) { $0.group = "Made-up Group" }
        }
        // The parts still there are given in the same read, over the time since the last one.
        let withoutNeural: MetricReadings = [
            Source.cpu: .known(10), Source.neural: Source.unknown, Source.memory: .known(2),
        ]
        #expect(try await source.sample(context: Source.after(5)) == withoutNeural)
        #expect(line.take().capabilitiesChanged == [ComponentPowerMetric.source])

        #expect(await source.capabilities() == Source.every)
        #expect(try await source.sample(context: Source.first) == Source.allUnknown)
        #expect(try await source.sample(context: Source.after(5)) == withoutNeural)
        // It is still gone, but the source looked for it a moment ago.
        #expect(line.take().isEmpty)
        #expect(reports.asked.subscriptions.last == ["CPU Energy", "DRAM0", "DRAM1"])

        // Back, it is found by the next look.
        reports.replace(with: PowerFixtures.all)
        await source.letGo()
        #expect(await source.capabilities() == Source.every)
        _ = try await source.sample(context: Source.first)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
    }

    @Test func `once counters were found, no look in the same run takes them away, and a new run decides afresh`(
    ) async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Source.begun(reports)
        reports.replace(with: [])
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }
        #expect(await source.capabilities() == Source.every)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }

        await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    /// The line of a run that has ended leads nowhere, so a source that kept it would wait for a request that never
    /// comes.
    @Test func `in a new run it asks on that run's line, at once, and no longer on the one before`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, before) = try await Source.begun(reports)
        reports.setMakesReports(false)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }
        #expect(before.take().capabilitiesChanged == [ComponentPowerMetric.source])

        reports.setMakesReports(true)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: line))
        #expect(await source.capabilities() == Source.every)
        reports.change("CPU Energy") { $0.group = "Made-up Group" }
        _ = try await source.sample(context: Source.first)
        #expect(line.take().capabilitiesChanged == [ComponentPowerMetric.source])
        #expect(before.take().isEmpty)
    }

    // MARK: - Letting go

    @Test func `letting go drops the subscription, and the next request makes another`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Source.begun(reports)
        await reports.untilHeld(1)
        await source.letGo()
        await reports.untilHeld(0)
        let asked = reports.asked.reports
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.after(5)) }
        #expect(reports.asked.reports == asked)

        #expect(await source.capabilities() == Source.every)
        await reports.untilHeld(1)
        // The time nobody looked is no part of a figure, even if a read were said to follow the last one.
        #expect(try await source.sample(context: Source.after(5)) == Source.allUnknown)
    }

    @Test func `a subscription made by a look that ends after the source let go is dropped`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        let stuck = StuckRead()
        let subscribe: ReportLibrary.Opener = { group, isWanted throws(ReportFailure) in
            stuck.block()
            return try reports.subscribe(group, isWanted)
        }
        let reader = OffPoolReader(label: "test")
        let source = ComponentPowerSource(subscribe: subscribe, reads: reader)
        let request = BackgroundCall { _ = await source.capabilities() }
        await stuck.untilStarted()
        await source.letGo()
        stuck.release()
        await request.wait()
        await reader.drained()
        // It did not look again either.
        #expect(reports.asked.subscriptions.count == 1)
        await reports.untilHeld(0)
    }

    @Test func `a look that waits for its next attempt makes none once the source let go`() async {
        let reports = ScriptedReports([])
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
        #expect(reports.asked.groups.count == 1)
        await source.letGo()
        held.finish()
        await request.wait()
        #expect(reports.asked.groups.count == 1)
    }

    @Test func `the subscription goes when the source does`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        do {
            let source = ComponentPowerSource(subscribe: reports.subscribe)
            #expect(await source.capabilities() == Source.every)
            await reports.untilHeld(1)
            #expect(await source.capabilities() == Source.every)
        }
        await reports.untilHeld(0)
    }

    // MARK: - Requests that cannot look

    @Test func `a cancelled request concludes nothing, and repeats the last answer`() async {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = await Source.connected(reports)
        let first = await inCancelledTask { await source.capabilities() }
        #expect(first == SourceCapabilities(coverage: [:], rule: ComponentPowerSource.rule))
        #expect(reports.asked.isNothing)
        // Its reads fail, so the sampler asks again within a minute.
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.first) }

        #expect(await source.capabilities() == Source.every)
        await source.letGo()
        #expect(await inCancelledTask { await source.capabilities() } == Source.every)
    }

    @Test func `behind a stuck call, a request repeats the last answer and a read fails`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let source = ComponentPowerSource(subscribe: reports.subscribe, reads: reader)
        #expect(await source.capabilities() == Source.every)

        let stuck = StuckRead()
        let held = BackgroundCall { _ = try? await reader.run { () throws(SampleFailure) in stuck.block() } }
        await stuck.untilStarted()
        reader.expireCurrentRead()
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Source.first) }
        await source.letGo()
        #expect(await source.capabilities() == Source.every)
        stuck.release()
        await held.wait()
        #expect(await source.capabilities() == Source.every)
        #expect(try await source.sample(context: Source.first) == Source.allUnknown)
    }
}
