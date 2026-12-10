// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What a System chart draws, worked out without drawing it (`SystemChartGeometry`): a line breaks where nothing was
/// read, nothing is drawn before a record begins or inside a break, an unknown is a gap and never a zero, and, at 24
/// hours and longer, two readings at one time are one (M1-13's review of chart history).
struct SystemChartTests {
    private let now = SystemSamples.now
    private let size = CGSize(width: 276, height: 56)

    private func at(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(seconds)
    }

    private func known(_ seconds: TimeInterval, _ value: Double) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .known(value))
    }

    private func unknown(_ seconds: TimeInterval) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .unknown(.notReported))
    }

    private func metric(
        _ points: [VitalPoint],
        gaps: [ObservationGap] = [],
        interval: TimeInterval? = nil,
        unit: VitalUnit = .fraction
    ) -> VitalMetric {
        VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: interval, points: points, gaps: gaps)
        )
    }

    private func lines(
        _ metric: VitalMetric,
        range: ChartRange = .lastHour,
        scale: SparklineScale = .fraction,
        columns: Int = 276
    ) -> [[CGPoint]] {
        SystemChartGeometry.lines(
            of: metric,
            in: range.window(endingAt: now),
            scale: scale,
            size: size,
            columns: columns
        )
    }

    // MARK: Two readings at one time

    /// At 24 hours and longer the newest bucket's value and the newest reading held to now share a time. Drawn as they
    /// are they would join by a vertical stroke from the bucket's mean to the reading: the later reading stands.
    @Test(arguments: [ChartRange.last24Hours, .last7Days, .last30Days])
    func `two readings at one time are drawn as one, with no vertical stroke`(range: ChartRange) {
        let metric = metric([
            known(-range.duration / 2, 0.30), known(-120, 0.35), known(-60, 0.40), known(-1, 0.40), known(-1, 0.80),
        ])
        // Every reading has a column of its own, so thinning keeps them all and only the duplicate is in question.
        let drawn = lines(metric, range: range, columns: 100_000)
        #expect(drawn.count == 1)
        let line = drawn[0]
        #expect(line.count == 4, "the two at the same time are one")
        for (before, after) in zip(line, line.dropFirst()) {
            #expect(after.x > before.x, "a stroke runs straight up or down at x = \(before.x)")
        }
        // The later reading is the one that stands: 0.80 of 56 is 11.2 from the top.
        #expect(abs((line.last?.y ?? 0) - 11.2) < 1e-9)
    }

    @Test func `readings that share a time are made one, the later standing`() {
        let time = at(-10)
        let line = [
            VitalSeries.Reading(time: at(-20), value: 1),
            VitalSeries.Reading(time: time, value: 2),
            VitalSeries.Reading(time: time, value: 3),
            VitalSeries.Reading(time: time, value: 4),
            VitalSeries.Reading(time: at(-5), value: 5),
        ]
        #expect(SystemChartGeometry.collapsed(line).map(\.value) == [1, 4, 5])
        #expect(SystemChartGeometry.collapsed([]).isEmpty)
        #expect(SystemChartGeometry.collapsed([line[1], line[2]]).map(\.value) == [3])
    }

    /// Two readings that are the whole line, at one time, are a dot and not a line of no length: nothing divides by a
    /// span of zero.
    @Test func `two readings at one time and nothing else are one dot`() {
        let drawn = lines(metric([known(-30, 0.2), known(-30, 0.6)]))
        #expect(drawn.count == 1)
        #expect(drawn[0].count == 1)
        #expect(drawn[0][0].y.isFinite && drawn[0][0].x.isFinite)
    }

    // MARK: Breaks, records that begin late, unknown

    @Test func `an unknown reading breaks the line and is never a zero`() {
        let drawn = lines(metric([
            known(-1800, 0.5),
            known(-1500, 0.5),
            unknown(-1200),
            known(-900, 0.5),
            known(-600, 0.5),
        ]))
        #expect(drawn.count == 2)
        #expect(drawn.allSatisfy { $0.count == 2 })
        // 0.5 is half the height from the top; a zero would be at the bottom, 56.
        #expect(drawn.flatMap { $0 }.allSatisfy { abs($0.y - 28) < 1e-9 })
    }

    @Test func `a real zero is drawn at the bottom and is not an unknown`() {
        let drawn = lines(metric([known(-1800, 0), known(-1200, 0), known(-600, 0)]))
        #expect(drawn.count == 1)
        #expect(drawn[0].allSatisfy { $0.y == 56 })
    }

    @Test func `a gap breaks the line and nothing is drawn inside it`() throws {
        let gap = try #require(ObservationGap(from: at(-1500), to: at(-900), reason: .notRunning))
        let drawn = lines(metric(
            [known(-2400, 0.4), known(-1800, 0.4), known(-1700, 0.4), known(-800, 0.4), known(-700, 0.4)],
            gaps: [gap]
        ))
        #expect(drawn.count == 2)
        // The gap runs from 1,500 to 900 seconds before now: from x = 161 to x = 207.
        let insideX: ClosedRange<CGFloat> = 276 * (1 - 1500.0 / 3600) ... 276 * (1 - 900.0 / 3600)
        #expect(drawn.flatMap { $0 }.filter { insideX.contains($0.x) }.isEmpty)
    }

    /// A record that begins at 10:30 leaves everything to its left empty: no baseline and no zero.
    @Test func `nothing is drawn before a record begins`() {
        let drawn = lines(metric([known(-900, 0.3), known(-600, 0.3), known(-300, 0.3)]))
        #expect(drawn.count == 1)
        #expect(drawn[0].first.map { $0.x >= 276 * 0.7 } == true)
    }

    @Test func `a lone reading between two breaks is a dot`() {
        let drawn = lines(metric([
            known(-2000, 0.4),
            unknown(-1800),
            known(-1500, 0.4),
            unknown(-1200),
            known(-900, 0.4),
        ]))
        #expect(drawn.count == 3)
        #expect(drawn.allSatisfy { $0.count == 1 })
    }

    @Test(arguments: [-0.1, 1.5, .nan, .infinity])
    func `a value that cannot be right is not drawn`(value: Double) {
        let drawn = lines(metric([known(-900, 0.3), known(-600, value), known(-300, 0.3)]))
        #expect(drawn.allSatisfy { $0.count == 1 }, "a line must not join across it")
        #expect(drawn.flatMap { $0 }.allSatisfy { $0.y.isFinite })
    }

    /// A line that stops: the newest reading is held to now only while it is recent, so a source that stopped does not
    /// draw a line to now.
    @Test func `a source that stopped is not held to now`() {
        let stale = metric([known(-3000, 0.5), known(-2000, 0.5)], interval: 5)
        let drawn = lines(stale)
        #expect((drawn.first?.last?.x ?? 0) < 276 * 0.6)
        let recent = metric([known(-3000, 0.5), known(-3, 0.5)], interval: 5)
        #expect(lines(recent).first?.last?.x == 276)
    }

    // MARK: Nothing to draw

    @Test func `a window or size with nothing in it draws no line`() {
        let line = metric([known(-100, 0.5), known(-50, 0.5)])
        let window = ChartRange.lastHour.window(endingAt: now)
        let empty = DateInterval(start: now, end: now)
        for (area, span) in [
            (size, empty),
            (CGSize(width: 0, height: 56), window),
            (CGSize(width: 276, height: 0), window),
        ] {
            #expect(SystemChartGeometry.lines(of: line, in: span, scale: .fraction, size: area, columns: 100).isEmpty)
        }
        #expect(SystemChartGeometry.lines(
            of: line,
            in: window,
            scale: .fraction,
            size: CGSize(width: CGFloat.nan, height: 56),
            columns: 100
        ).isEmpty)
        #expect(lines(VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: line.series)).isEmpty)
        #expect(lines(metric([])).isEmpty)
    }

    // MARK: Pixels

    @Test(arguments: [
        (CGFloat(276), CGFloat(2), 552), (276, 1, 276), (275.5, 2, 551), (0.1, 1, 1), (0, 2, 1), (-5, 2, 1),
        (.nan, 2, 1), (.infinity, 2, 1), (1e12, 2, Int(Int32.max)), (100, 0, 1), (100, .nan, 1),
    ])
    func `a chart has a column for each device pixel, and at least one`(width: CGFloat, scale: CGFloat, columns: Int) {
        #expect(SystemChartGeometry.columns(width: width, displayScale: scale) == columns)
    }

    /// A month of readings in a chart a few hundred points wide is a few hundred points, and a line is never joined.
    @Test func `readings are thinned to the pixels there are`() {
        let points = (0 ... 2880).map { known(-Double(2880 - $0) * 900, 0.5 + 0.4 * sin(Double($0) / 5)) }
        let drawn = lines(metric(points), range: .last30Days, columns: 200)
        let count = drawn.reduce(0) { $0 + $1.count }
        #expect(count <= 4 * 200)
        #expect(count > 100)
        for line in drawn {
            for (before, after) in zip(line, line.dropFirst()) {
                #expect(after.x >= before.x)
            }
        }
    }

    // MARK: The shape that strokes it

    @Test func `the shape's path is finite for the chart's rectangle, a dot included`() {
        let shape = SystemChartShape(
            metric: metric([known(-3000, 0.5), unknown(-2500), known(-2000, 0.4), unknown(-1500), known(-1000, 0.6)]),
            window: ChartRange.lastHour.window(endingAt: now),
            scale: .fraction,
            pixelsPerPoint: 2
        )
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 276, height: 56))
        #expect(!path.isEmpty)
        #expect(path.boundingRect.minX >= 0 && path.boundingRect.maxX <= 276)
        #expect(path.boundingRect.minY >= 0 && path.boundingRect.maxY <= 56)
        #expect(shape.path(in: .zero).isEmpty)
    }

    /// The chart draws a series with two points at one time without a trap, at every range, in an image.
    @MainActor
    @Test(arguments: [ChartRange.last24Hours, .last7Days, .last30Days])
    func `a chart with two readings at one time renders`(range: ChartRange) throws {
        let line = SystemMetricLine(
            now: SystemSamples.recent(.fraction, 0.8),
            history: VitalSeries(
                readInterval: 5,
                points: [known(-range.duration / 2, 0.3), known(-1, 0.4), known(-1, 0.8)]
            ),
            note: .none
        )
        let overview = SystemOverview(
            now: now,
            range: range,
            cpu: SystemCPUPanel(usage: line, load: SystemSamples.recent(.load, 1), users: nil),
            memory: nil, network: nil, disk: nil, battery: nil, topUsers: nil
        )
        let image = try WindowCheck.image(of: SystemPreviewContent.whole(overview, depth: .glance), scheme: .light)
        #expect(image.width > 0)
    }
}
