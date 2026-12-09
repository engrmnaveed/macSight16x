// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// Made-up metrics read every ten seconds, with values from a formula: the last hour before the clock's time.
struct FormulaProvider: VitalsProvider {
    static let source = MetricSourceID("crash-test")
    let clock: WriterClock
    let metrics: [MetricID]

    init(clock: WriterClock, metricCount: Int) {
        self.clock = clock
        metrics = (0 ..< metricCount).map { MetricID("crash.share", instance: .index($0)) }
    }

    func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        [Self.source: SourceCapabilities(coverage: ["crash.share": .exact], rule: .standard)]
    }

    func latestSample(of source: MetricSourceID) async -> MetricSample? {
        guard source == Self.source, let time = times(since: .distantPast).last else { return nil }
        let readings = Dictionary(uniqueKeysWithValues: metrics.enumerated().map { ($1, value($0, time)) })
        return MetricSample(source: source, time: Date(timeIntervalSince1970: time), readings: readings)
    }

    func metrics(of source: MetricSourceID) async -> Set<MetricID> {
        source == Self.source && !times(since: .distantPast).isEmpty ? Set(metrics) : []
    }

    func latest(of metric: MetricID) async -> MetricPoint? {
        await points(of: metric, since: .distantPast).last
    }

    func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        guard let index = metrics.firstIndex(of: metric) else { return [] }
        return times(since: date).map { MetricPoint(time: Date(timeIntervalSince1970: $0), value: value(index, $0)) }
    }

    func points(of metric: MetricID, last limit: Int) async -> [MetricPoint] {
        await Array(points(of: metric, since: .distantPast).suffix(limit))
    }

    func gaps(of _: MetricSourceID, since _: Date) async -> [ObservationGap] {
        []
    }

    /// Has no facts: it stands in for the sampler's readings only.
    func facts<Facts: VitalsFacts>(_: Facts.Type) async -> Observed<Facts> {
        .unknown(.notCovered)
    }

    func updates() async -> AsyncStream<VitalsUpdate> {
        AsyncStream { $0.finish() }
    }

    func setAttention(_: VitalsAttention) async {}

    private func value(_ index: Int, _ time: TimeInterval) -> Observed<Double> {
        .known(Double((Int(time) / 10 + index * 7) % 100) / 100)
    }

    private func times(since date: Date) -> [TimeInterval] {
        let now = clock.now().wall.timeIntervalSince1970
        let first = max(date.timeIntervalSince1970, now - 3590)
        return Array(stride(from: (first / 10).rounded(.up) * 10, through: now, by: 10))
    }
}
