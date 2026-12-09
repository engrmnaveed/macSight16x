// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
import SightUI
import Testing

/// Sparkline scale, trend and geometry.
struct SparklineTests {
    typealias Fix = VitalsFixture

    // MARK: Scale

    @Test func `a fraction runs from 0 to 100 percent, whatever the readings`() {
        let scale = SparklineScale.shared(by: [Fix.metric(.fraction, Fix.flat(0.23))], in: Fix.window)
        #expect(scale == .fraction)
        #expect(scale.position(of: 0.61) == 0.61)
        #expect(scale.position(of: 1.7) == 1)
        #expect(scale.position(of: -0.2) == 0)
    }

    @Test func `rates share one scale up to the larger peak in the window`() {
        let received = VitalSeries(points: [Fix.point(10, 4_200_000), Fix.point(-5, 9_000_000)])
        let sent = VitalSeries(points: [Fix.point(10, 310_000)])
        let scale = SparklineScale.shared(
            by: [Fix.metric(.bytesPerSecond, received), Fix.metric(.bytesPerSecond, sent)],
            in: Fix.window
        )
        #expect(scale.top == 4_200_000) // the reading before the window does not count
        #expect(scale.position(of: 310_000) == 310_000.0 / 4_200_000)
    }

    @Test func `a quiet rate or size keeps 100 KB/s as its top`() {
        #expect(SparklineScale.rateFloor == 100_000)
        let scale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, Fix.flat(512))], in: Fix.window)
        #expect(scale.top == 100_000)
        #expect(SparklineScale.shared(by: [Fix.metric(.bytes, .empty)], in: Fix.window).top == 100_000)
        let justOver = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, Fix.flat(100_001))], in: Fix.window)
        #expect(justOver.top == 100_001)
    }

    @Test(arguments: [0, -1, .nan, .infinity] as [Double])
    func `a top that is not positive and finite becomes 1`(top: Double) {
        #expect(SparklineScale(top: top).top == 1)
    }

    // MARK: Trend

    private func trend(_ series: VitalSeries, _ scale: SparklineScale = .fraction) -> VitalTrend {
        let unit: VitalUnit = scale == .fraction ? .fraction : .bytesPerSecond
        return VitalTrend(metric: Fix.metric(unit, series), in: Fix.window, scale: scale)
    }

    @Test func `a tenth of the height or more is rising or falling, less is steady`() {
        // Ramps over 60 s: the thirds' means differ by two thirds of the ramp.
        #expect(trend(Fix.ramp(from: 0.20, to: 0.35)) == .rising) // means differ by 0.1
        #expect(trend(Fix.ramp(from: 0.35, to: 0.20)) == .falling)
        #expect(trend(Fix.ramp(from: 0.20, to: 0.34)) == .steady)
        #expect(trend(Fix.flat(0.23)) == .steady)
    }

    @Test func `a rate's trend is measured on the scale its line is drawn on`() {
        let scale = SparklineScale(top: 4_200_000)
        #expect(trend(Fix.ramp(from: 1_000_000, to: 2_000_000), scale) == .rising)
        #expect(trend(Fix.ramp(from: 300_000, to: 600_000), scale) == .steady) // small beside the peak
    }

    /// Idle noise is not a trend: a fraction on its fixed 0 to 100 percent scale, and a rate on a scale whose top
    /// is at least `SparklineScale.rateFloor` (100 KB/s), the least span a rate's sparkline has.
    @Test func `a flat series with noise is steady`() {
        let wobble = { (second: Int) in Double((second * 7919) % 11) / 10 - 0.5 } // -0.5 to 0.5, no drift
        let cpu = VitalSeries(points: (0 ... 60).map { Fix.point(TimeInterval($0), 0.23 + 0.06 * wobble($0)) })
        #expect(trend(cpu) == .steady)
        let idle = VitalSeries(points: (0 ... 60).map { Fix.point(TimeInterval($0), 2000 + 3000 * wobble($0)) })
        let idleScale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, idle)], in: Fix.window)
        #expect(idleScale.top == 100_000)
        #expect(trend(idle, idleScale) == .steady)
        let busy = VitalSeries(points: (0 ... 60).map { Fix.point(TimeInterval($0), 4_200_000 + 400_000 * wobble($0)) })
        let busyScale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, busy)], in: Fix.window)
        #expect(trend(busy, busyScale) == .steady)
    }

    @Test func `with no reading in the first or last third there is no trend yet`() {
        let lateStart = VitalSeries(points: [Fix.point(30, 0.1), Fix.point(59, 0.9)])
        #expect(trend(lateStart) == .notEnoughReadings)
        let stopped = VitalSeries(points: [Fix.point(0, 0.1), Fix.point(30, 0.9)])
        #expect(trend(stopped) == .notEnoughReadings)
        #expect(trend(.empty) == .notEnoughReadings)
    }

    @Test func `readings outside the window and unknown readings do not count`() {
        let series = VitalSeries(points: [
            Fix.point(-30, 0.9), Fix.point(5, 0.2), Fix.unknown(10), Fix.point(50, 0.21), Fix.point(90, 0.9),
        ])
        #expect(trend(series) == .steady)
    }

    // MARK: Geometry

    private let size = CGSize(width: 60, height: 16)

    private func geometry(_ series: VitalSeries, _ scale: SparklineScale = .fraction) -> [[CGPoint]] {
        SparklineGeometry(metric: Fix.metric(.fraction, series), window: Fix.window, scale: scale, size: size).lines
    }

    @Test func `time runs left to right and the value bottom to top`() {
        let lines = geometry(VitalSeries(points: [Fix.point(0, 0), Fix.point(30, 0.5), Fix.point(60, 1)]))
        #expect(lines == [[CGPoint(x: 0, y: 16), CGPoint(x: 30, y: 8), CGPoint(x: 60, y: 0)]])
    }

    @Test func `a gap makes two lines and draws nothing between them`() {
        let series = VitalSeries(
            points: [Fix.point(0, 0.5), Fix.point(10, 0.5), Fix.point(40, 0.5), Fix.point(50, 0.5)],
            gaps: [Fix.gap(15, 40)]
        )
        #expect(geometry(series) == [
            [CGPoint(x: 0, y: 8), CGPoint(x: 10, y: 8)],
            [CGPoint(x: 40, y: 8), CGPoint(x: 50, y: 8)],
        ])
    }

    @Test func `a line that crosses the left edge starts at the edge, at the value it passes through there`() {
        let series = VitalSeries(points: [Fix.point(-10, 0), Fix.point(10, 1)])
        #expect(geometry(series) == [[CGPoint(x: 0, y: 8), CGPoint(x: 10, y: 0)]])
    }

    @Test func `a line that crosses the right edge ends at the edge`() {
        let series = VitalSeries(points: [Fix.point(50, 0), Fix.point(70, 1)])
        #expect(geometry(series) == [[CGPoint(x: 50, y: 16), CGPoint(x: 60, y: 8)]])
    }

    @Test func `a line that spans the whole window is cut at both edges`() throws {
        let series = VitalSeries(points: [Fix.point(-60, 0), Fix.point(120, 1)])
        let lines = geometry(series)
        let line = try #require(lines.first)
        #expect(lines.count == 1)
        #expect(line.map(\.x) == [0, 60])
    }

    @Test func `a lone reading is a line of one point`() {
        let series = VitalSeries(points: [Fix.point(0, 0.5), Fix.unknown(20), Fix.point(30, 0.5), Fix.unknown(40)])
        #expect(geometry(series) == [[CGPoint(x: 0, y: 8)], [CGPoint(x: 30, y: 8)]])
    }

    @Test func `readings before the window that do not reach it draw nothing`() {
        let series = VitalSeries(points: [
            Fix.point(-30, 0.5),
            Fix.point(-20, 0.5),
            Fix.unknown(-10),
            Fix.point(30, 0.5),
        ])
        #expect(geometry(series) == [[CGPoint(x: 30, y: 8)]])
    }

    @Test func `nothing is drawn for no readings, an empty window or no room`() {
        #expect(geometry(.empty).isEmpty)
        let instant = DateInterval(start: Fix.now, duration: 0)
        let half = Fix.metric(.fraction, Fix.flat(0.5))
        #expect(SparklineGeometry(metric: half, window: instant, scale: .fraction, size: size).lines.isEmpty)
        #expect(SparklineGeometry(metric: half, window: Fix.window, scale: .fraction, size: .zero).lines.isEmpty)
    }
}
