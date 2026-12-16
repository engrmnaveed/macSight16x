// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A dropdown's chart strokes its lines thinned to the plot's pixel columns (docs/engineering/views.md §2, §6.10): in
/// each column at most the first, lowest, highest and last reading of each line, so a peak, a dip, every break and the
/// newest point are kept, and no value is drawn that was not in the line.
struct VitalChartThinningTests {
    /// The sample day's hour, ending at 10:02.
    static let window = DateInterval(start: VitalsFixture.now.addingTimeInterval(-3600), end: VitalsFixture.now)

    /// The plot's pixel columns at 2×: 290 pt.
    static let columns = 580

    static func point(_ second: Double, _ value: Double) -> VitalPoint {
        VitalPoint(time: window.start.addingTimeInterval(second), reading: .known(value))
    }

    static func metric(_ points: [VitalPoint], gaps: [ObservationGap] = [], interval: TimeInterval = 1) -> VitalMetric {
        VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: interval, points: points, gaps: gaps)
        )
    }

    /// The lines as the chart had them before thinning, and as it strokes them.
    static func drawn(_ metric: VitalMetric, columns: Int = columns) -> (
        full: [[VitalSeries.Reading]],
        kept: [[VitalSeries.Reading]]
    ) {
        let full = metric.lines(in: window)
        return (full, VitalChartGeometry.thinned(full, in: window, columns: columns))
    }

    // MARK: A dense hour

    /// The sampler's hour: a reading every second, so about six to each column at 2×.
    @Test func `a reading every second is stroked as at most four a column`() {
        let points = (0 ... 3600).map { Self.point(Double($0), 0.3 + 0.2 * sin(Double($0) / 7)) }
        let (full, kept) = Self.drawn(Self.metric(points))
        #expect(full.joined().count == 3601)
        #expect(kept.joined().count <= 4 * Self.columns)
        #expect(kept.joined().count < full.joined().count / 2)
        // The shape strokes the thinned lines: as many points in its path as readings kept.
        let shape = VitalChartShape(lines: full, window: Self.window, scale: .fraction, pixelsPerPoint: 2)
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 290, height: DropdownLayout.chartHeight))
        #expect(Self.pointCount(path) == kept.joined().count)
    }

    /// The samples' lines hold a reading every five seconds, at most two to a column at 2×: thinning keeps every one,
    /// so the reference images are drawn from the same points as before.
    @Test func `a line with at most two readings a column is kept whole`() {
        let points = stride(from: 0.0, through: 3600, by: 5).map { second in
            Self.point(second, 0.1 + second.truncatingRemainder(dividingBy: 35) / 100)
        }
        let (full, kept) = Self.drawn(Self.metric(points, interval: 5))
        #expect(kept == full)
    }

    // MARK: What is kept

    /// One column crowded with readings around a spike and a dip, a gap, an unknown reading, and the value held to now.
    @Test func `a peak, a dip, each break and the newest point are kept`() throws {
        var points = (0 ..< 3599).map { Self.point(Double($0), 0.4) }
        // Inside one column of 6.2 seconds: a spike, then a dip, neither at the column's ends.
        points[1801] = Self.point(1801, 0.9)
        points[1803] = Self.point(1803, 0.05)
        // An unknown reading breaks the line.
        points[2400] = VitalPoint(time: Self.window.start.addingTimeInterval(2400), reading: .unknown(.notReported))
        let gap = try #require(ObservationGap(
            from: Self.window.start.addingTimeInterval(1000.5),
            to: Self.window.start.addingTimeInterval(1001),
            reason: .sourceFailed
        ))
        // The newest reading is a second old: held flat to now.
        let (full, kept) = Self.drawn(Self.metric(points, gaps: [gap]))
        #expect(full.count == 3)
        #expect(kept.count == 3)
        let all = Array(kept.joined())
        #expect(all.contains { $0.value == 0.9 && $0.time == Self.window.start.addingTimeInterval(1801) })
        #expect(all.contains { $0.value == 0.05 && $0.time == Self.window.start.addingTimeInterval(1803) })
        for (line, thinned) in zip(full, kept) {
            #expect(thinned.first == line.first)
            #expect(thinned.last == line.last)
        }
        #expect(kept.last?.last == VitalSeries.Reading(time: Self.window.end, value: 0.4))
        #expect(kept[0].last?.time == Self.window.start.addingTimeInterval(1000))
        #expect(kept[1].first?.time == Self.window.start.addingTimeInterval(1001))
    }

    /// Seeded lines read every second, with values that wander, ties, unknown readings and gaps, at the plot's columns
    /// at 1×, 2× and 3×: each thinned line is a part of its full line, in order, with its ends, its highest and lowest
    /// reading, at most four readings a column, the same breaks, and the newest point.
    @Test(arguments: [0x5EED_0001, 0x5EED_0002, 0x5EED_0003, 0x5EED_0004] as [UInt64])
    func `seeded lines keep every peak, break and newest point`(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        let metric = Self.randomMetric(&random)
        for columns in [290, 580, 870] {
            let (full, kept) = Self.drawn(metric, columns: columns)
            #expect(kept.count == full.count, "\(columns) columns: a line was joined or lost")
            for (line, thinned) in zip(full, kept) {
                #expect(Self.isSubsequence(thinned, of: line), "\(columns) columns: a reading made up or moved")
                #expect(thinned.first == line.first && thinned.last == line.last, "\(columns) columns: an end lost")
                #expect(thinned.map(\.value).max() == line.map(\.value).max(), "\(columns) columns: a peak lost")
                #expect(thinned.map(\.value).min() == line.map(\.value).min(), "\(columns) columns: a dip lost")
                let crowded = Dictionary(grouping: thinned) {
                    ChartDecimation.column(of: $0.time, in: Self.window, columns: columns)
                }.values.map(\.count).max() ?? 0
                #expect(crowded <= 4, "\(columns) columns: \(crowded) readings in one column")
            }
            #expect(kept.last?.last == full.last?.last, "\(columns) columns: the newest point lost")
        }
    }

    // MARK: Helpers

    /// An hour read every second, wandering, with a few levels so values tie, about one unknown reading in 400 and
    /// one gap in 600 seconds; its newest reading a second old, so it is held to now.
    static func randomMetric(_ random: inout SplitMix64) -> VitalMetric {
        var value = 0.5
        var points: [VitalPoint] = []
        var gaps: [ObservationGap] = []
        for second in 0 ..< 3600 {
            value = min(max(value + (random.unit() - 0.5) / 5, 0), 1)
            let reading: Observed<Double> = random.unit() < 0.0025 ? .unknown(.notReported)
                : .known((value * 40).rounded() / 40)
            points.append(VitalPoint(time: window.start.addingTimeInterval(Double(second)), reading: reading))
            if random.unit() < 1.0 / 600, let gap = ObservationGap(
                from: window.start.addingTimeInterval(Double(second) + 0.5),
                to: window.start.addingTimeInterval(Double(second) + 1),
                reason: .sourceFailed
            ) {
                gaps.append(gap)
            }
        }
        return metric(points, gaps: gaps)
    }

    static func isSubsequence(_ part: [VitalSeries.Reading], of whole: [VitalSeries.Reading]) -> Bool {
        var index = whole.startIndex
        for reading in part {
            guard let found = whole[index...].firstIndex(of: reading) else { return false }
            index = whole.index(after: found)
        }
        return true
    }

    /// How many points a path moves or draws to.
    static func pointCount(_ path: Path) -> Int {
        var count = 0
        path.cgPath.applyWithBlock { element in
            if [.moveToPoint, .addLineToPoint].contains(element.pointee.type) {
                count += 1
            }
        }
        return count
    }
}
