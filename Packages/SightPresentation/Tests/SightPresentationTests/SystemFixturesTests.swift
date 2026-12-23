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

    /// The seconds in which the live source is read and has a figure, as its own test in a sampler holds them
    /// (`ComponentPowerSamplerTests`): looked at from 100.5 to 119.5 seconds and again from 199.5, when it has let go.
    /// Looked away from for four seconds, it has not, and its next figure is over the time between.
    @Test func `the parts' power is read, and has a figure, when the live source's has`() {
        let looks = [101 ... 119, 200 ... 213, 218 ... 226]
        let reads = SensorReads()
        var figures: [Int: Bool] = [:]
        for second in 1 ... 226 {
            let isWatched = looks.contains { $0.contains(second) }
            let samples = reads.samples(
                at: second,
                watched: isWatched ? [ComponentPowerMetric.source] : [],
                time: History.base,
                values: SystemValues()
            )
            for sample in samples where sample.source == ComponentPowerMetric.source {
                figures[second] = sample.readings[MetricID(ComponentPowerMetric.cpu)] == .known(6.1)
            }
        }
        #expect(figures == [
            101: false, 105: false, 110: true, 115: true, 200: false, 205: true, 210: true, 220: true, 225: true,
        ])
    }

    /// The temperatures are read at the next second after a look begins, or in their own when it goes on from the one
    /// before; the fans and the GPU every five seconds with nobody looking.
    @Test func `the other sensors are read when the live sources are`() {
        let reads = SensorReads()
        var seconds: [MetricSourceID: [Int]] = [:]
        for second in 1 ... 42 {
            let isWatched = (13 ... 16).contains(second) || (21 ... 24).contains(second) || second > 40
            let samples = reads.samples(
                at: second,
                watched: isWatched ? SystemPresence.overviewSources : [],
                time: History.base,
                values: SystemValues()
            )
            for sample in samples {
                seconds[sample.source, default: []].append(second)
            }
        }
        #expect(seconds == [
            TemperatureMetric.source: [13, 14, 16, 22, 24, 41, 42],
            FanMetric.source: [5, 10, 13, 14, 15, 16, 20, 21, 22, 23, 24, 25, 30, 35, 40, 41, 42],
            GPUMetric.source: [5, 10, 13, 14, 15, 16, 20, 21, 22, 23, 24, 25, 30, 35, 40, 41, 42],
        ])
    }
}
