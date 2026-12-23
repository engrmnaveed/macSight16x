// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import Testing

/// Runs of readings, and where a line breaks (architecture §6.3).
struct VitalSeriesTests {
    typealias Fix = VitalsFixture

    private func runTimes(_ series: VitalSeries) -> [[TimeInterval]] {
        series.runs(as: .fraction).map { run in run.map { $0.time.timeIntervalSince(Fix.window.start) } }
    }

    @Test func `points are kept oldest first, and readings at the same time keep their order`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(10, 3), Fix.point(0, 1), Fix.point(10, 4), Fix.point(5, 2)]
        )
        #expect(series.points.map(\.reading) == [.known(1), .known(2), .known(3), .known(4)])
    }

    @Test func `readings with nothing between them make one run`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(0, 0.1), Fix.point(1, 0.2), Fix.point(2, 0.3)])
        #expect(runTimes(series) == [[0, 1, 2]])
    }

    @Test func `an unknown reading breaks the line and is not drawn`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.unknown(1), Fix.point(2, 0.3), Fix.point(3, 0.4)]
        )
        #expect(runTimes(series) == [[0], [2, 3]])
    }

    @Test func `a gap that starts between two readings breaks the line`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.point(5, 0.2), Fix.point(15, 0.3)],
            gaps: [Fix.gap(10, 15)]
        )
        #expect(runTimes(series) == [[0, 5], [15]])
    }

    @Test func `a gap that ended before the next reading still breaks the line`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.point(20, 0.2)],
            gaps: [Fix.gap(5, 10)]
        )
        #expect(runTimes(series) == [[0], [20]])
    }

    /// §6.3: a consumer treats the first point inside a gap as the gap's end.
    @Test func `the first reading inside a gap ends it, so the line goes on after it`() {
        // Published as 7 to 20; the reading at 10 ends it at 10.
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.point(5, 0.2), Fix.point(10, 0.3), Fix.point(15, 0.4)],
            gaps: [Fix.gap(7, 20)]
        )
        #expect(runTimes(series) == [[0, 5], [10, 15]])
    }

    @Test func `a gap that starts at a reading's time leaves nothing missing before it`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(5, 0.1), Fix.point(10, 0.2)],
            gaps: [Fix.gap(10, 15)]
        )
        #expect(runTimes(series) == [[5, 10]])
    }

    /// Boundary: a gap that starts at a reading's time is ended by that reading (`<=` in `runs(as:)`), so it breaks
    /// nothing after it.
    @Test func `a gap that starts at a reading's time is ended by it, and the line goes on`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(5, 0.1), Fix.point(10, 0.2), Fix.point(15, 0.3)],
            gaps: [Fix.gap(10, 15)]
        )
        #expect(runTimes(series) == [[5, 10, 15]])
    }

    @Test func `an unknown reading inside a gap also ends it`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.unknown(10), Fix.point(11, 0.2), Fix.point(12, 0.3)],
            gaps: [Fix.gap(5, 30)]
        )
        #expect(runTimes(series) == [[0], [11, 12]])
    }

    @Test(arguments: [-1, -0.01, .nan, .infinity, -.infinity, 1.5, 10, 1.000001] as [Double])
    func `a reading that cannot be right breaks the line and is never drawn as zero or clamped`(value: Double) {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(0, 0.1), Fix.point(1, value), Fix.point(2, 0.3)])
        #expect(runTimes(series) == [[0], [2]])
    }

    @Test func `a share within rounding error above 1 is drawn at 1, and only a share has a ceiling`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.9), Fix.point(1, 1 + 1e-12), Fix.point(2, 0.95)]
        )
        #expect(series.runs(as: .fraction).first?.map(\.value) == [0.9, 1, 0.95])
        let rate = VitalSeries(readInterval: nil, points: [Fix.point(0, 0.9), Fix.point(1, 1.5), Fix.point(2, 10)])
        #expect(rate.runs(as: .bytesPerSecond).first?.map(\.value) == [0.9, 1.5, 10])
    }

    @Test(arguments: [(1, 1), (1 + 1e-9, 1), (1 + 2e-9, nil), (1.5, nil), (0, 0), (-1e-12, nil)] as [(Double, Double?)])
    func `a share runs from 0 to 1, and rounding error above 1 reads as 1`(reading: Double, value: Double?) {
        #expect(VitalUnit.fraction.value(of: reading) == value)
    }

    @Test func `a rate or a size can be any finite number from zero up`() {
        #expect(VitalUnit.bytesPerSecond.value(of: 1e12) == 1e12)
        #expect(VitalUnit.bytes.value(of: 1.5) == 1.5)
        #expect(VitalUnit.bytes.value(of: -1) == nil)
        #expect(VitalUnit.bytesPerSecond.value(of: .infinity) == nil)
    }

    /// A temperature is the only value that can be below zero; the three have the limits the formatter writes within.
    @Test func `a temperature, a fan's speed and a power are right within their own limits`() {
        let right: [VitalUnit: [Double]] = [
            .celsius: [-50, -5, 0, 58, 150], .revolutions: [0, -0.0, 2350, 10000], .watts: [0, 14.2, 999.9],
        ]
        let wrong: [VitalUnit: [Double]] = [
            .celsius: [-50.1, 150.1, .nan, .infinity], .revolutions: [-1, 10001, .nan, .infinity],
            .watts: [-0.1, 999.95, .nan, .infinity],
        ]
        for (unit, readings) in right {
            #expect(readings.map(unit.value(of:)) == readings, "\(unit)")
        }
        for (unit, readings) in wrong {
            #expect(readings.allSatisfy { unit.value(of: $0) == nil }, "\(unit)")
        }
    }

    @Test func `gaps given out of order are put in order`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 1), Fix.point(10, 1), Fix.point(20, 1)],
            gaps: [Fix.gap(15, 18), Fix.gap(5, 8)]
        )
        #expect(runTimes(series) == [[0], [10], [20]])
    }

    @Test func `the open gap is one that started after the newest reading`() {
        let open = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 1), Fix.point(5, 1)],
            gaps: [Fix.gap(2, 3), Fix.gap(10, 15)]
        )
        #expect(open.openGap(at: Fix.now) == Fix.gap(10, 15))
        let closed = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 1), Fix.point(12, 1)],
            gaps: [Fix.gap(10, 15)]
        )
        #expect(closed.openGap(at: Fix.now) == nil)
        let nothingRead = VitalSeries(readInterval: nil, points: [], gaps: [Fix.gap(0, 5, .notRunning)])
        #expect(nothingRead.openGap(at: Fix.now) == Fix.gap(0, 5, .notRunning))
        #expect(VitalSeries.empty.openGap(at: Fix.now) == nil)
    }

    /// Boundary: a gap that starts at the newest reading's time was ended by it, so the series is not inside it.
    @Test func `a gap that starts at the newest reading is not open`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.1), Fix.point(5, 0.2)],
            gaps: [Fix.gap(5, 10)]
        )
        #expect(series.openGap(at: Fix.now) == nil)
        let metric = Fix.metric(.fraction, series)
        #expect(metric.state(at: Fix.now) == .value(0.2))
        let justAfter = VitalSeries(readInterval: nil, points: [Fix.point(5, 0.2)], gaps: [Fix.gap(5.001, 10)])
        #expect(justAfter.openGap(at: Fix.now) == Fix.gap(5.001, 10))
    }

    /// The Mac's clock can be set back: what is dated after now is ignored, not taken as current.
    @Test func `points and gaps dated after now are not current`() {
        let series = VitalSeries(
            readInterval: 1,
            points: [Fix.point(50, 0.2), Fix.point(65, 0.9)],
            gaps: [Fix.gap(70, 75)]
        )
        #expect(series.current(at: Fix.now) == Fix.point(50, 0.2))
        #expect(series.openGap(at: Fix.now) == nil)
        #expect(series.current(at: Fix.at(65)) == Fix.point(65, 0.9))
        #expect(series.openGap(at: Fix.at(70)) == Fix.gap(70, 75), "a gap that starts at now has started")
        #expect(series.current(at: Fix.at(49)) == nil)
    }

    @Test func `an interval that is not positive and finite is no interval`() {
        for interval in [0, -1, .nan, .infinity] as [TimeInterval] {
            #expect(VitalSeries(readInterval: interval, points: []).readInterval == nil)
        }
        #expect(VitalSeries(readInterval: 30, points: []).readInterval == 30)
    }
}
