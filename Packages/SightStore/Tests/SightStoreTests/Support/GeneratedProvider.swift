// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals

/// A vitals provider that makes its points from a formula, for simulations of days or a year. Every metric is read
/// on the same grid of whole seconds; like the sampler, it shows only the last hour before its clock's time.
struct GeneratedProvider: VitalsProvider {
    let clock: ManualStoreClock
    let source: MetricSourceID
    let metrics: [MetricID]
    let interval: TimeInterval
    /// The monotonic clock when the simulated sampler started: it has no points from before then, wherever the wall
    /// clock has been set since.
    let startedMonotonic: TimeInterval
    let value: @Sendable (Int, TimeInterval) -> Observed<Double>
    /// Where a test holds it, before a metric is read.
    var held: HeldReading?

    init(
        clock: ManualStoreClock,
        source: MetricSourceID = "generated",
        metrics: [MetricID],
        interval: TimeInterval = 10,
        value: @escaping @Sendable (Int, TimeInterval) -> Observed<Double> = Self.sawtooth
    ) {
        self.clock = clock
        self.source = source
        self.metrics = metrics
        self.interval = interval
        startedMonotonic = clock.now().monotonic
        self.value = value
    }

    /// A value that differs by metric and moves with time, with every 97th reading unknown.
    static let sawtooth: @Sendable (Int, TimeInterval) -> Observed<Double> = { index, seconds in
        let step = Int(seconds.rounded())
        return step % 97 == 0 ? .unknown(.notReported) : .known(Double((step + index * 37) % 1000) / 10)
    }

    /// `count` made-up metrics, some with an index and some with a name.
    static func metrics(_ count: Int) -> [MetricID] {
        (0 ..< count).map { index in
            switch index % 3 {
            case 0: MetricID("generated.share", instance: .index(index))
            case 1: MetricID("generated.rate", instance: .named(ObservedString("made-up-\(index)")))
            default: MetricID("generated.bytes", instance: .index(index))
            }
        }
    }

    var capabilities: SourceCapabilities {
        SourceCapabilities(
            coverage: Dictionary(uniqueKeysWithValues: Set(metrics.map(\.name)).map { ($0, .exact) }),
            rule: SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(interval))
        )
    }

    func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        [source: capabilities]
    }

    func latestSample(of id: MetricSourceID) async -> MetricSample? {
        guard id == source, let time = times(since: .distantPast).last else { return nil }
        let readings = Dictionary(uniqueKeysWithValues: metrics.enumerated().map { index, metric in
            (metric, value(index, time))
        })
        return MetricSample(source: source, time: Date(timeIntervalSince1970: time), readings: readings)
    }

    func metrics(of id: MetricSourceID) async -> Set<MetricID> {
        id == source && !times(since: .distantPast).isEmpty ? Set(metrics) : []
    }

    func latest(of metric: MetricID) async -> MetricPoint? {
        await points(of: metric, last: 1).first
    }

    func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        guard let index = metrics.firstIndex(of: metric) else { return [] }
        await held?.pass()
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

    /// The read times in the last hour, at or after a date.
    private func times(since date: Date) -> [TimeInterval] {
        let reading = clock.now()
        let now = reading.wall.timeIntervalSince1970
        let running = reading.monotonic - startedMonotonic
        let first = max(date.timeIntervalSince1970, now - 3600 + 0.5, now - running)
        var time = (first / interval).rounded(.up) * interval
        var times: [TimeInterval] = []
        while time <= now {
            times.append(time)
            time += interval
        }
        return times
    }
}

extension StoreFixture {
    /// Moves the clock on and pulls every `step` seconds until `duration` has passed.
    func simulate(
        _ provider: any VitalsProvider,
        for duration: TimeInterval,
        pullEvery step: TimeInterval = 600
    ) async throws {
        let end = clock.wall.addingTimeInterval(duration)
        while clock.wall < end {
            clock.advance(by: min(step, end.timeIntervalSince(clock.wall)))
            try await store.pull(from: provider)
        }
    }

    /// Every row of a table, as text, for comparing a table before and after.
    func dump(_ table: String, where condition: String = "1") async throws -> [String] {
        try await store.database.pool.read { connection in
            try Row.fetchAll(connection, sql: "SELECT * FROM " + table + " WHERE " + condition + " ORDER BY 1, 2")
                .map(\.description)
        }
    }
}
