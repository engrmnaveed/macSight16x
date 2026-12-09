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

    @Test func `rates share one scale up to the higher of their lines in the window`() {
        let received = VitalSeries(readInterval: nil, points: [Fix.point(10, 4_200_000), Fix.point(20, 2_000_000)])
        let sent = VitalSeries(readInterval: nil, points: [Fix.point(10, 310_000)])
        let scale = SparklineScale.shared(
            by: [Fix.metric(.bytesPerSecond, received), Fix.metric(.bytesPerSecond, sent)],
            in: Fix.window
        )
        #expect(scale.top == 4_200_000)
        #expect(scale.position(of: 310_000) == 310_000.0 / 4_200_000)
    }

    /// The line is cut where it crosses the window's left edge, so its height there counts and the reading before
    /// the window does not: the line is never drawn past the top.
    @Test func `a line that enters the window from above sets the top where it crosses the edge`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(-5, 9_000_000), Fix.point(10, 4_200_000)])
        let scale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, series)], in: Fix.window)
        #expect(scale.top == 7_400_000) // 9.0 MB/s at -5 s to 4.2 MB/s at 10 s passes 7.4 MB/s at 0 s
    }

    @Test func `points after now do not set the top`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(30, 200_000), Fix.point(65, 9_000_000)])
        #expect(SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, series)], in: Fix.window).top == 200_000)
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
        let cpu = VitalSeries(
            readInterval: nil,
            points: (0 ... 60).map { Fix.point(TimeInterval($0), 0.23 + 0.06 * wobble($0)) }
        )
        #expect(trend(cpu) == .steady)
        let idle = VitalSeries(
            readInterval: nil,
            points: (0 ... 60).map { Fix.point(TimeInterval($0), 2000 + 3000 * wobble($0)) }
        )
        let idleScale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, idle)], in: Fix.window)
        #expect(idleScale.top == 100_000)
        #expect(trend(idle, idleScale) == .steady)
        let busy = VitalSeries(
            readInterval: nil,
            points: (0 ... 60).map { Fix.point(TimeInterval($0), 4_200_000 + 400_000 * wobble($0)) }
        )
        let busyScale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, busy)], in: Fix.window)
        #expect(trend(busy, busyScale) == .steady)
    }

    @Test func `with no reading in the first or last third there is no trend yet`() {
        let lateStart = VitalSeries(readInterval: nil, points: [Fix.point(30, 0.1), Fix.point(59, 0.9)])
        #expect(trend(lateStart) == .notEnoughReadings)
        let stopped = VitalSeries(readInterval: nil, points: [Fix.point(0, 0.1), Fix.point(30, 0.9)])
        #expect(trend(stopped) == .notEnoughReadings)
        #expect(trend(.empty) == .notEnoughReadings)
    }

    /// The line's points count: a reading before the window only through the height where the line crosses the
    /// left edge, unknown readings and points after now not at all.
    @Test func `the trend counts the line's points, not the readings around them`() {
        let series = VitalSeries(readInterval: nil, points: [
            Fix.point(-30, 0.9), Fix.point(5, 0.2), Fix.unknown(10), Fix.point(50, 0.21), Fix.point(90, 0.9),
        ])
        // First third: 0.3 at the edge (0.9 at -30 s to 0.2 at 5 s) and 0.2; last third: 0.21. Steady.
        #expect(trend(series) == .steady)
        let edgeOnly = VitalSeries(
            readInterval: nil,
            points: [Fix.point(-30, 0.9), Fix.point(30, 0.3), Fix.point(50, 0.3)]
        )
        // First third: 0.6 at the edge only; last third: 0.3. Falling, although no reading is in the first third.
        #expect(trend(edgeOnly) == .falling)
    }

    // MARK: Geometry

    private let size = CGSize(width: 60, height: 16)

    private func geometry(_ series: VitalSeries, _ scale: SparklineScale = .fraction) -> [[CGPoint]] {
        SparklineGeometry(metric: Fix.metric(.fraction, series), window: Fix.window, scale: scale, size: size).lines
    }

    @Test func `time runs left to right and the value bottom to top`() {
        let lines = geometry(VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0), Fix.point(30, 0.5), Fix.point(60, 1)]
        ))
        #expect(lines == [[CGPoint(x: 0, y: 16), CGPoint(x: 30, y: 8), CGPoint(x: 60, y: 0)]])
    }

    @Test func `a gap makes two lines and draws nothing between them`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.5), Fix.point(10, 0.5), Fix.point(40, 0.5), Fix.point(50, 0.5)],
            gaps: [Fix.gap(15, 40)]
        )
        #expect(geometry(series) == [
            [CGPoint(x: 0, y: 8), CGPoint(x: 10, y: 8)],
            [CGPoint(x: 40, y: 8), CGPoint(x: 50, y: 8)],
        ])
    }

    @Test func `a line that crosses the left edge starts at the edge, at the value it passes through there`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(-10, 0), Fix.point(10, 1)])
        #expect(geometry(series) == [[CGPoint(x: 0, y: 8), CGPoint(x: 10, y: 0)]])
    }

    /// The window ends now. A point dated after it (the Mac's clock was set back) is ignored, not taken as current.
    @Test func `a point dated after now is ignored`() {
        let series = VitalSeries(readInterval: 30, points: [Fix.point(50, 0), Fix.point(70, 1)])
        #expect(geometry(series) == [[CGPoint(x: 50, y: 16), CGPoint(x: 60, y: 16)]], "held from 50 s, not drawn to 1")
        let unheld = VitalSeries(readInterval: nil, points: [Fix.point(50, 0), Fix.point(70, 1)])
        #expect(geometry(unheld) == [[CGPoint(x: 50, y: 16)]])
    }

    // MARK: Holding the newest value to now

    /// The disk is read every 30 seconds. Its line runs to now while the newest reading is at most one interval
    /// plus `VitalSeries.holdSlack` old.
    @Test(arguments: [(25, true), (30, true), (32, true), (32.5, false), (60, false)] as [(TimeInterval, Bool)])
    func `a slow source's line is held flat to now while its newest reading is recent`(age: TimeInterval, held: Bool) {
        let newest = 60 - age
        let series = VitalSeries(readInterval: 30, points: [Fix.point(newest - 30, 0.25), Fix.point(newest, 0.5)])
        let ends = geometry(series).last?.last
        #expect(ends == (held ? CGPoint(x: 60, y: 8) : CGPoint(x: newest, y: 8)))
        #expect(VitalSeries.holdSlack == 2)
    }

    /// Read hourly, a reading fifty minutes old is still the value now, but no reading falls in the minute drawn:
    /// no line, so no flat line and no trend that no reading supports.
    @Test func `with no real reading in the window there is no line, however long the interval`() {
        let hourly = VitalSeries(readInterval: 3600, points: [Fix.point(-2940, 0.5)])
        #expect(geometry(hourly).isEmpty)
        let justBefore = VitalSeries(readInterval: 3600, points: [Fix.point(-30, 0.5)])
        #expect(geometry(justBefore).isEmpty)
        let scale = SparklineScale.shared(by: [Fix.metric(.bytesPerSecond, hourly)], in: Fix.window)
        #expect(scale.top == 100_000, "a value with no line does not set the top")
        // One real reading inside the window is enough: the line crosses the edge and is held to now.
        let oneInside = VitalSeries(readInterval: 30, points: [Fix.point(-25, 0.5), Fix.point(5, 0.5)])
        #expect(geometry(oneInside) == [[CGPoint(x: 0, y: 8), CGPoint(x: 5, y: 8)]], "5 s is 55 s old: not held")
    }

    @Test func `nothing is held across a gap, an unknown reading or a value that cannot be right`() {
        let open = VitalSeries(readInterval: 30, points: [Fix.point(40, 0.5)], gaps: [Fix.gap(45, 75)])
        #expect(geometry(open) == [[CGPoint(x: 40, y: 8)]])
        let unknown = VitalSeries(readInterval: 30, points: [Fix.point(30, 0.5), Fix.unknown(40)])
        #expect(geometry(unknown) == [[CGPoint(x: 30, y: 8)]])
        let invalid = VitalSeries(readInterval: 30, points: [Fix.point(30, 0.5), Fix.point(40, 1.5)])
        #expect(geometry(invalid) == [[CGPoint(x: 30, y: 8)]])
        let noInterval = VitalSeries(readInterval: nil, points: [Fix.point(59, 0.5)])
        #expect(geometry(noInterval) == [[CGPoint(x: 59, y: 8)]])
    }

    /// A point at a gap's start ends the gap (architecture §6.3), so the value it read is held.
    @Test func `a gap that starts at the newest reading does not stop the hold`() {
        let series = VitalSeries(readInterval: 30, points: [Fix.point(40, 0.5)], gaps: [Fix.gap(40, 70)])
        #expect(geometry(series) == [[CGPoint(x: 40, y: 8), CGPoint(x: 60, y: 8)]])
    }

    @Test func `a source that cannot read draws nothing, so nothing is held`() {
        let series = VitalSeries(readInterval: 30, points: [Fix.point(50, 0.5)])
        for availability in [VitalAvailability.unavailable(nil), .notAnsweredYet] {
            let metric = VitalMetric(unit: .fraction, availability: availability, series: series)
            #expect(SparklineGeometry(metric: metric, window: Fix.window, scale: .fraction, size: size).lines.isEmpty)
        }
    }

    /// Read every 30 seconds, the minute's first third may hold no reading and its last third none either. The line
    /// still crosses the left edge and is held to now, so the trend is the line's, not "no trend yet".
    @Test func `a healthy slow source has a trend`() {
        let steady = VitalSeries(readInterval: 30, points: [-25, 5, 35].map { Fix.point($0, 0.41) })
        #expect(trend(steady) == .steady)
        let filling = VitalSeries(
            readInterval: 30,
            points: [Fix.point(-25, 0.2), Fix.point(5, 0.3), Fix.point(35, 0.6)]
        )
        #expect(trend(filling) == .rising)
        let stale = VitalSeries(readInterval: 30, points: [-25, 5].map { Fix.point($0, 0.41) })
        #expect(trend(stale) == .notEnoughReadings, "55 s old: not held, so the last third is empty")
    }

    @Test func `a lone reading is a line of one point`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(0, 0.5), Fix.unknown(20), Fix.point(30, 0.5), Fix.unknown(40)]
        )
        #expect(geometry(series) == [[CGPoint(x: 0, y: 8)], [CGPoint(x: 30, y: 8)]])
    }

    @Test func `readings before the window that do not reach it draw nothing`() {
        let series = VitalSeries(readInterval: nil, points: [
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
