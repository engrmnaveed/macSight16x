// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Synchronization

/// A sampler whose wall clock a test moves while it runs. Like the real sampler it stamps each reading with the wall
/// clock when the reading is taken, keeps an hour, and drops the readings stamped at or after a newer one, as its
/// ring does when the clock is set back. Each reading's value is its true time, in seconds since
/// `StoreFixture.midnight`, so a test can tell which minute it belongs to. It starts empty.
final class WalkedSampler: VitalsProvider, Sendable {
    static let source: MetricSourceID = "walked"
    static let metric = MetricID("walked.value")

    let clock: ManualStoreClock
    let interval: TimeInterval
    /// The monotonic clock at true time zero.
    private let origin: TimeInterval
    /// The true time from which it reads.
    private let started: TimeInterval
    /// From which true time on the wall clock had which offset from true time, oldest first.
    private let offsets = Mutex<[Offset]>([Offset(from: 0, seconds: 0)])

    struct Offset {
        let from: TimeInterval
        let seconds: TimeInterval
    }

    init(clock: ManualStoreClock, every interval: TimeInterval = 5) {
        self.clock = clock
        self.interval = interval
        started = clock.wall.timeIntervalSince(StoreFixture.midnight)
        origin = clock.now().monotonic - started
    }

    /// Seconds since `StoreFixture.midnight` by the monotonic clock.
    var trueTime: TimeInterval {
        clock.now().monotonic - origin
    }

    /// Moves the wall clock by `seconds` now; readings from now on carry the new time.
    func walk(by seconds: TimeInterval) {
        let now = trueTime
        offsets.withLock { $0.append(Offset(from: now, seconds: ($0.last?.seconds ?? 0) + seconds)) }
        clock.setWall(clock.wall.addingTimeInterval(seconds))
    }

    /// What the ring holds now: the readings of the last hour, in the order they were taken.
    private func ring() -> [MetricPoint] {
        let now = trueTime
        let list = offsets.withLock { $0 }
        var points: [MetricPoint] = []
        var time = (max(started, now - 3600) / interval).rounded(.up) * interval
        while time <= now {
            let offset = list.last { $0.from <= time }?.seconds ?? 0
            let stamp = StoreFixture.midnight.addingTimeInterval(time + offset)
            while let newest = points.last, newest.time >= stamp {
                points.removeLast()
            }
            points.append(MetricPoint(time: stamp, value: .known(time)))
            time += interval
        }
        return points
    }

    func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        let rule = SamplingRule(whileWatched: .seconds(interval), otherwise: .seconds(interval))
        return [Self.source: SourceCapabilities(coverage: [Self.metric.name: .exact], rule: rule)]
    }

    func latestSample(of id: MetricSourceID) async -> MetricSample? {
        guard id == Self.source, let newest = ring().last else { return nil }
        return MetricSample(source: id, time: newest.time, readings: [Self.metric: newest.value])
    }

    func metrics(of id: MetricSourceID) async -> Set<MetricID> {
        id == Self.source ? [Self.metric] : []
    }

    func latest(of metric: MetricID) async -> MetricPoint? {
        metric == Self.metric ? ring().last : nil
    }

    func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        metric == Self.metric ? ring().filter { $0.time >= date } : []
    }

    func points(of metric: MetricID, last limit: Int) async -> [MetricPoint] {
        metric == Self.metric ? Array(ring().suffix(limit)) : []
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
}
