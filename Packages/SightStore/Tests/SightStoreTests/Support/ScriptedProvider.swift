// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// A vitals provider whose points and gaps a test writes. Like the sampler, it shows only what was recorded in the
/// last hour before its clock's time, and nothing after it.
actor ScriptedProvider: VitalsProvider {
    private let clock: ManualStoreClock
    private var sourceCapabilities: [MetricSourceID: SourceCapabilities] = [:]
    private var sourceOf: [MetricID: MetricSourceID] = [:]
    private var recorded: [MetricID: [MetricPoint]] = [:]
    private var recordedGaps: [MetricSourceID: [ObservationGap]] = [:]

    init(clock: ManualStoreClock) {
        self.clock = clock
    }

    private var now: Date {
        clock.wall
    }

    func setCapabilities(_ capabilities: SourceCapabilities, of source: MetricSourceID) {
        sourceCapabilities[source] = capabilities
    }

    /// Adds points of a metric of a source. They may be given in any order.
    func record(_ metric: MetricID, of source: MetricSourceID, _ points: [MetricPoint]) {
        sourceOf[metric] = source
        recorded[metric, default: []].append(contentsOf: points)
        recorded[metric]?.sort { $0.time < $1.time }
    }

    func record(_ gap: ObservationGap, of source: MetricSourceID) {
        recordedGaps[source, default: []].append(gap)
    }

    /// Forgets everything, as a new sampler in a new launch starts empty.
    func forgetPoints() {
        recorded = [:]
        recordedGaps = [:]
    }

    private func visible(_ metric: MetricID) -> [MetricPoint] {
        let cutoff = now.addingTimeInterval(-3600)
        return (recorded[metric] ?? []).filter { $0.time > cutoff && $0.time <= now }
    }

    func capabilities() -> [MetricSourceID: SourceCapabilities] {
        sourceCapabilities
    }

    func latestSample(of source: MetricSourceID) -> MetricSample? {
        var readings: MetricReadings = [:]
        var newest: Date?
        for (metric, owner) in sourceOf where owner == source {
            if let point = visible(metric).last {
                readings[metric] = point.value
                newest = max(newest ?? point.time, point.time)
            }
        }
        return newest.map { MetricSample(source: source, time: $0, readings: readings) }
    }

    func latest(of metric: MetricID) -> MetricPoint? {
        visible(metric).last
    }

    func points(of metric: MetricID, since date: Date) -> [MetricPoint] {
        visible(metric).filter { $0.time >= date }
    }

    func points(of metric: MetricID, last limit: Int) -> [MetricPoint] {
        Array(visible(metric).suffix(limit))
    }

    func gaps(of source: MetricSourceID, since date: Date) -> [ObservationGap] {
        let cutoff = now.addingTimeInterval(-3600)
        return (recordedGaps[source] ?? []).filter { $0.to >= date && $0.to > cutoff && $0.from <= now }
    }

    func updates() -> AsyncStream<VitalsUpdate> {
        AsyncStream { $0.finish() }
    }

    func setAttention(_: VitalsAttention) {}
}
