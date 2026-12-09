// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import Testing

/// Runs of readings, and where a line breaks (architecture §6.3).
struct VitalSeriesTests {
    typealias Fix = VitalsFixture

    private func runTimes(_ series: VitalSeries) -> [[TimeInterval]] {
        series.runs.map { run in run.map { $0.time.timeIntervalSince(Fix.window.start) } }
    }

    @Test func `points are kept oldest first, and readings at the same time keep their order`() {
        let series = VitalSeries(points: [Fix.point(10, 3), Fix.point(0, 1), Fix.point(10, 4), Fix.point(5, 2)])
        #expect(series.points.map(\.reading) == [.known(1), .known(2), .known(3), .known(4)])
    }

    @Test func `readings with nothing between them make one run`() {
        let series = VitalSeries(points: [Fix.point(0, 0.1), Fix.point(1, 0.2), Fix.point(2, 0.3)])
        #expect(runTimes(series) == [[0, 1, 2]])
    }

    @Test func `an unknown reading breaks the line and is not drawn`() {
        let series = VitalSeries(points: [Fix.point(0, 0.1), Fix.unknown(1), Fix.point(2, 0.3), Fix.point(3, 0.4)])
        #expect(runTimes(series) == [[0], [2, 3]])
    }

    @Test func `a gap that starts between two readings breaks the line`() {
        let series = VitalSeries(
            points: [Fix.point(0, 0.1), Fix.point(5, 0.2), Fix.point(15, 0.3)],
            gaps: [Fix.gap(10, 15)]
        )
        #expect(runTimes(series) == [[0, 5], [15]])
    }

    @Test func `a gap that ended before the next reading still breaks the line`() {
        let series = VitalSeries(points: [Fix.point(0, 0.1), Fix.point(20, 0.2)], gaps: [Fix.gap(5, 10)])
        #expect(runTimes(series) == [[0], [20]])
    }

    /// §6.3: a consumer treats the first point inside a gap as the gap's end.
    @Test func `the first reading inside a gap ends it, so the line goes on after it`() {
        // Published as 7 to 20; the reading at 10 ends it at 10.
        let series = VitalSeries(
            points: [Fix.point(0, 0.1), Fix.point(5, 0.2), Fix.point(10, 0.3), Fix.point(15, 0.4)],
            gaps: [Fix.gap(7, 20)]
        )
        #expect(runTimes(series) == [[0, 5], [10, 15]])
    }

    @Test func `a gap that starts at a reading's time leaves nothing missing before it`() {
        let series = VitalSeries(points: [Fix.point(5, 0.1), Fix.point(10, 0.2)], gaps: [Fix.gap(10, 15)])
        #expect(runTimes(series) == [[5, 10]])
    }

    @Test func `an unknown reading inside a gap also ends it`() {
        let series = VitalSeries(
            points: [Fix.point(0, 0.1), Fix.unknown(10), Fix.point(11, 0.2), Fix.point(12, 0.3)],
            gaps: [Fix.gap(5, 30)]
        )
        #expect(runTimes(series) == [[0], [11, 12]])
    }

    @Test(arguments: [-1, -0.01, .nan, .infinity, -.infinity] as [Double])
    func `a reading that cannot be right breaks the line and is never drawn as zero`(value: Double) {
        let series = VitalSeries(points: [Fix.point(0, 0.1), Fix.point(1, value), Fix.point(2, 0.3)])
        #expect(runTimes(series) == [[0], [2]])
    }

    @Test func `gaps given out of order are put in order`() {
        let series = VitalSeries(
            points: [Fix.point(0, 1), Fix.point(10, 1), Fix.point(20, 1)],
            gaps: [Fix.gap(15, 18), Fix.gap(5, 8)]
        )
        #expect(runTimes(series) == [[0], [10], [20]])
    }

    @Test func `the open gap is one that started after the newest reading`() {
        let open = VitalSeries(points: [Fix.point(0, 1), Fix.point(5, 1)], gaps: [Fix.gap(2, 3), Fix.gap(10, 15)])
        #expect(open.openGap == Fix.gap(10, 15))
        let closed = VitalSeries(points: [Fix.point(0, 1), Fix.point(12, 1)], gaps: [Fix.gap(10, 15)])
        #expect(closed.openGap == nil)
        let nothingRead = VitalSeries(points: [], gaps: [Fix.gap(0, 5, .notRunning)])
        #expect(nothingRead.openGap == Fix.gap(0, 5, .notRunning))
        #expect(VitalSeries.empty.openGap == nil)
    }
}
