// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// The System feed's fixture: the hour made once for every world is the hour a world would record, so the suites that
/// take it test what they tested when each world recorded its own (M1-33).
@Suite(.hangCeiling)
@MainActor
struct SystemFixturesTests {
    @Test func `the hour made once is the hour recorded sample by sample`() async {
        let adopted = await SystemWorld.make()
        await adopted.record(from: -3599)
        // Each sample through the provider's own `record(_:)`, in order, in one call: a call per sample is the cost
        // this fixture removes.
        let recorded = ScriptedProvider(table: SystemTable.laptop)
        await recorded.record(stride(from: -3599.0, through: 0, by: 1).flatMap { adopted.samples(at: $0) })
        let held = await adopted.provider.recording
        let fresh = await recorded.recording
        #expect(held == SystemWorld.sampleHour)
        #expect(held == fresh)
        #expect(held.points[MetricID(CPUMetric.usage)]?.count == 3600)
        #expect(held.points[MetricID(BatteryMetric.charge)]?.count == 720)
    }

    /// Values changed, a source stopped, a shorter stretch, or a provider that holds something already: the world
    /// records its own.
    @Test func `a world whose hour differs records its own`() async {
        var changed = await SystemWorld.make()
        changed.values.usage = { _ in 0.5 }
        await changed.record(from: -3599)
        #expect(await changed.provider.latest(of: MetricID(CPUMetric.usage))?.value == .known(0.5))

        var stopped = await SystemWorld.make()
        stopped.stopped = [CPUFacts.source: -30]
        await stopped.record(from: -3599)
        let stoppedAt = await stopped.provider.latest(of: MetricID(CPUMetric.usage))?.time
        #expect(stoppedAt == History.base.addingTimeInterval(-30))

        let short = await SystemWorld.make()
        await short.record(from: -60)
        #expect(await short.provider.recording.points[MetricID(CPUMetric.usage)]?.count == 61)

        let twice = await SystemWorld.make()
        await twice.record(from: -3599, through: -3599)
        await twice.record(from: -3599)
        #expect(await twice.provider.recording.points[MetricID(CPUMetric.usage)]?.count == 3601)
    }

    /// Kept in time order, as the sampler's ring keeps it, a point replaces every point at or after its time, and
    /// only those.
    @Test func `a recording in time order drops what a point's time repeats`() {
        let usage = MetricID(CPUMetric.usage)
        var recording = ScriptedRecording()
        for (second, value) in [(0.0, 0.1), (1, 0.2), (2, 0.3), (3, 0.4), (1, 0.9), (1.5, 0.8)] {
            recording.record(
                MeterSample.cpu(value, at: History.base.addingTimeInterval(second)),
                keepingTimeOrder: true
            )
        }
        let kept = [(0.0, 0.1), (1, 0.9), (1.5, 0.8)].map { second, value in
            MetricPoint(time: History.base.addingTimeInterval(second), value: .known(value))
        }
        #expect(recording.points[usage] == kept)
    }
}
