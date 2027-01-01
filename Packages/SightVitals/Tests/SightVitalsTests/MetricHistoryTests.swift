// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct MetricHistoryTests {
    static let start = Date(timeIntervalSince1970: 1_796_342_400)
    static let cpu = MetricSourceID("cpu")
    static let core0 = MetricID(StandIn.value, instance: .index(0))
    static let core1 = MetricID(StandIn.value, instance: .index(1))

    static func at(_ seconds: Double) -> Date {
        start.addingTimeInterval(seconds)
    }

    static func sample(_ seconds: Double, _ readings: MetricReadings) -> MetricSample {
        MetricSample(source: cpu, time: at(seconds), readings: readings)
    }

    static func gap(_ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap {
        ObservationGap(from: at(from), to: at(to), reason: reason)!
    }

    @Test func `each reading goes to its metric's ring`() {
        var history = MetricHistory()
        history.record(Self.sample(0, [Self.core0: .known(0.1), Self.core1: .unknown(.notReported)]))
        history.record(Self.sample(1, [Self.core0: .known(0.2), Self.core1: .known(0.3)]))
        #expect(history.points(of: Self.core0, since: .distantPast).map(\.value) == [.known(0.1), .known(0.2)])
        #expect(history.points(of: Self.core1, since: .distantPast).map(\.value) == [
            .unknown(.notReported),
            .known(0.3),
        ])
        #expect(history.latest(of: Self.core1) == MetricPoint(time: Self.at(1), value: .known(0.3)))
        #expect(history.points(of: Self.core0, last: 1) == [MetricPoint(time: Self.at(1), value: .known(0.2))])
        #expect(history.latest(of: MetricID(StandIn.other)) == nil)
    }

    @Test func `the ring expires points after the hour and its five minute allowance`() {
        var history = MetricHistory()
        for step in 0 ... 780 {
            history.record(Self.sample(Double(step * 5), [Self.core0: .known(1)]))
        }
        let points = history.points(of: Self.core0, since: .distantPast)
        #expect(points.first?.time == Self.at(5))
        #expect(points.last?.time == Self.at(3900))
        #expect(points.count == 780)
    }

    @Test func `a metric that stops appearing is dropped once the extra minutes expire`() {
        var history = MetricHistory()
        history.record(Self.sample(0, [Self.core0: .known(1), Self.core1: .known(1)]))
        for minute in 1 ... 64 {
            history.record(Self.sample(Double(minute * 60), [Self.core0: .known(1)]))
        }
        #expect(history.latest(of: Self.core1) != nil)
        history.record(Self.sample(3900, [Self.core0: .known(1)]))
        #expect(history.latest(of: Self.core1) == nil)
        #expect(history.metrics == [Self.core0])
    }

    // MARK: - Metrics of a source

    @Test func `a source's metrics are those with points, each under the source that recorded it`() {
        let disk = MetricSourceID("disk")
        let free = MetricID(StandIn.other, instance: .index(0))
        var history = MetricHistory()
        #expect(history.metrics(of: Self.cpu).isEmpty)

        history.record(Self.sample(0, [Self.core0: .known(1), Self.core1: .unknown(.notReported)]))
        history.record(MetricSample(source: disk, time: Self.at(0), readings: [free: .known(2)]))
        // A point with no value is still a point: the metric was read.
        #expect(history.metrics(of: Self.cpu) == [Self.core0, Self.core1])
        #expect(history.metrics(of: disk) == [free])
        #expect(history.metrics(of: "gpu").isEmpty)
    }

    @Test func `a metric that came and went stays among its source's metrics for the hour`() {
        var history = MetricHistory()
        history.record(Self.sample(0, [Self.core0: .known(1)]))
        // An interface that was up for one read.
        history.record(Self.sample(60, [Self.core0: .known(1), Self.core1: .known(1)]))
        for minute in 2 ... 60 {
            history.record(Self.sample(Double(minute * 60), [Self.core0: .known(1)]))
        }
        #expect(history.metrics(of: Self.cpu) == [Self.core0, Self.core1])
        // Once its only point is an hour old, it is among them no more, whether or not it has been swept.
        #expect(history.metrics(of: Self.cpu, after: Self.at(60)) == [Self.core0])
        history.record(Self.sample(3960, [Self.core0: .known(1)]))
        #expect(history.metrics(of: Self.cpu) == [Self.core0])
    }

    // MARK: - Gaps

    @Test func `gaps with the same reason and no sample between merge`() {
        var history = MetricHistory()
        history.record(Self.sample(0, [Self.core0: .known(1)]))
        history.record(Self.gap(1, 1, .sourceFailed), of: Self.cpu)
        history.record(Self.gap(2, 2, .sourceFailed), of: Self.cpu)
        history.record(Self.gap(3, 4, .sourceFailed), of: Self.cpu)
        #expect(history.gaps(of: Self.cpu, since: .distantPast) == [Self.gap(1, 4, .sourceFailed)])
    }

    @Test func `a sample or another reason starts a new gap`() {
        var history = MetricHistory()
        history.record(Self.gap(1, 1, .sourceFailed), of: Self.cpu)
        history.record(Self.sample(2, [Self.core0: .known(1)]))
        history.record(Self.gap(3, 3, .sourceFailed), of: Self.cpu)
        history.record(Self.gap(4, 5, .fellBehind), of: Self.cpu)
        #expect(history.gaps(of: Self.cpu, since: .distantPast) == [
            Self.gap(1, 1, .sourceFailed),
            Self.gap(3, 3, .sourceFailed),
            Self.gap(4, 5, .fellBehind),
        ])
        #expect(history.gaps(of: Self.cpu, since: Self.at(3.5)) == [Self.gap(4, 5, .fellBehind)])
        #expect(history.gaps(of: MetricSourceID("power"), since: .distantPast).isEmpty)
    }

    @Test func `a closed gap is not extended by the next one`() {
        var history = MetricHistory()
        history.record(Self.gap(5, 5, .sourceFailed), of: Self.cpu)
        history.closeGap(of: Self.cpu)
        history.record(Self.gap(1800, 1800, .sourceFailed), of: Self.cpu)
        #expect(history.gaps(of: Self.cpu, since: .distantPast) == [
            Self.gap(5, 5, .sourceFailed),
            Self.gap(1800, 1800, .sourceFailed),
        ])
    }

    @Test func `reads leave out what is older than a cutoff`() {
        var history = MetricHistory()
        for second in 0 ..< 5 {
            history.record(Self.sample(Double(second), [Self.core0: .known(Double(second))]))
        }
        history.record(Self.gap(1, 1, .sourceFailed), of: Self.cpu)
        let cutoff = Self.at(2)
        #expect(history.latest(of: Self.core0, after: Self.at(4)) == nil)
        #expect(history.latest(of: Self.core0, after: cutoff)?.time == Self.at(4))
        #expect(history.points(of: Self.core0, since: .distantPast, after: cutoff).map(\.time) == [
            Self.at(3),
            Self.at(4),
        ])
        #expect(history.points(of: Self.core0, last: 4, after: cutoff).count == 2)
        #expect(history.gaps(of: Self.cpu, since: .distantPast, after: cutoff).isEmpty)
    }

    @Test func `gaps expire with their readings`() {
        var history = MetricHistory()
        history.record(Self.gap(1, 2, .notRunning), of: Self.cpu)
        history.record(Self.sample(3, [Self.core0: .known(1)]))
        history.record(Self.sample(3603, [Self.core0: .known(1)]))
        #expect(history.gaps(of: Self.cpu, since: .distantPast).count == 1)
        history.record(Self.sample(3903, [Self.core0: .known(1)]))
        #expect(history.gaps(of: Self.cpu, since: .distantPast).isEmpty)
    }
}
