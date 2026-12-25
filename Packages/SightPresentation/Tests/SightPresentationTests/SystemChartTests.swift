// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What System's charts draw between two times they are worked out (docs/engineering/views.md §11): at 1 h, the
/// series worked out with the readings since added as read, which must draw the same lines as working it all out
/// again; at longer ranges, the series as worked out.
@Suite(.hangCeiling)
struct SystemChartTests {
    typealias Fix = History

    /// The lines a series draws over the hour ending at a time, as seconds from `base` and values.
    static func lines(_ series: VitalSeries, endingAt now: Date) -> [[String]] {
        let metric = VitalMetric(unit: .fraction, availability: .available, series: series)
        return metric.lines(in: ChartRange.lastHour.window(endingAt: now)).map { run in
            run.map { String(format: "%.3f=%.4f", Fix.seconds($0.time), $0.value) }
        }
    }

    /// A seeded world: a source read every second for an hour and more, with stretches in which it read nothing
    /// known, failed, or was not read at all, values that cannot be right, and sometimes a stop at the end.
    struct World: CustomStringConvertible {
        let points: [VitalPoint]
        let gaps: [ObservationGap]
        let slowest: TimeInterval
        let workedAt: Date
        let now: Date
        let story: String

        var description: String {
            story
        }

        static func make(seed: UInt64) -> World {
            var random = SplitMix64(seed: seed)
            let slowest: TimeInterval = [5, 10, 60][Int(random.next() % 3)]
            let workedAt = Fix.at(3700 + random.unit())
            let now = workedAt.addingTimeInterval(1 + random.unit() * 58)
            let stopsAt = random.unit() < 0.3 ? now.addingTimeInterval(-random.unit() * 90) : now
            var points: [VitalPoint] = []
            var gaps: [ObservationGap] = []
            var story = "seed \(seed), slowest \(slowest), stops \(Fix.seconds(stopsAt))"
            var second = 0.0
            while Fix.at(second) <= now {
                let time = Fix.at(second)
                let roll = random.unit()
                if roll < 0.004 {
                    // Not read for a while, with no gap: a source unavailable, or read only while watched.
                    let quiet = 3 + random.unit() * 150
                    story += ", quiet \(second)+\(Int(quiet))"
                    second += quiet.rounded()
                    continue
                }
                if roll < 0.008 {
                    let length = 1 + Double(Int(random.unit() * 30))
                    if let gap = ObservationGap(
                        from: time,
                        to: time.addingTimeInterval(length),
                        reason: .sourceFailed
                    ) {
                        gaps.append(gap)
                    }
                    story += ", gap \(second)+\(Int(length))"
                    second += length
                    continue
                }
                if time <= stopsAt {
                    let reading: Observed<Double> = switch random.unit() {
                    case ..<0.01: .unknown(.notReported)
                    case ..<0.015: .known(1.5)
                    default: .known(0.2 + 0.1 * random.unit())
                    }
                    points.append(VitalPoint(time: time, reading: reading))
                }
                second += 1
            }
            return World(
                points: points,
                gaps: gaps,
                slowest: slowest,
                workedAt: workedAt,
                now: now,
                story: story
            )
        }

        /// What the sampler held at a time: the points at or before it, and the gaps it had recorded.
        func tail(at time: Date, from start: Date? = nil) -> HistoryTail {
            HistoryTail(
                series: VitalSeries(
                    readInterval: 1,
                    points: points.filter { $0.time <= time && $0.time >= (start ?? .distantPast) },
                    gaps: gaps.filter { $0.from <= time }
                ),
                slowestInterval: slowest
            )
        }
    }

    /// At 1 h the line drawn between two workings-out is the line working it out again would draw, whatever the
    /// tail did meanwhile: readings, breaks, values that cannot be right, a source that stopped or came back.
    @Test(arguments: 0 ..< 240)
    func `the hour's line between two workings-out is the line working it out again draws`(seed: Int) {
        let world = World.make(seed: UInt64(seed) &* 0x9E37_79B9 &+ 17)
        let chart = SystemChart(
            range: .lastHour,
            now: world.workedAt,
            unit: .fraction,
            stored: .notRead,
            tail: world.tail(at: world.workedAt)
        )
        let stitched = chart.series(
            tail: world.tail(at: world.now, from: chart.anchor),
            unit: .fraction,
            now: world.now,
            start: SystemChart.TailStart(of: world.tail(at: world.now), at: world.now)
        )
        let fresh = HistorySeries(
            range: .lastHour,
            now: world.now,
            unit: .fraction,
            stored: .notRead,
            tail: world.tail(at: world.now)
        ).series
        #expect(Self.lines(stitched, endingAt: world.now) == Self.lines(fresh, endingAt: world.now), "\(world)")
        #expect(stitched.readInterval == fresh.readInterval, "\(world)")
    }

    @Test func `a reading that comes after the chart is worked out is drawn at the next wakeup`() {
        let tail0 = Fix.tail(Fix.readings(from: -3500, to: 100, 0.3))
        let chart = SystemChart(range: .lastHour, now: Fix.at(100.5), unit: .fraction, stored: .notRead, tail: tail0)
        let tail1 = Fix.tail(Fix.readings(from: 100, to: 101, 0.3) + [Fix.point(102, 0.9)])
        let start = SystemChart.TailStart(reading: Fix.at(-3500), record: Fix.at(-3500))
        let series = chart.series(tail: tail1, unit: .fraction, now: Fix.at(102.5), start: start)
        #expect(series.points.last == Fix.point(102, 0.9))
        #expect(series.readInterval == 1)
        #expect(chart.worked.series.points.last == Fix.point(100, 0.3))
    }

    @Test func `at longer ranges the series is drawn as it was worked out`() {
        let tail0 = Fix.tail(Fix.readings(from: -3500, to: 100, 0.3))
        let chart = SystemChart(
            range: .last24Hours,
            now: Fix.at(100.5),
            unit: .fraction,
            stored: .unavailable,
            tail: tail0
        )
        let tail1 = Fix.tail(Fix.readings(from: -3500, to: 130, 0.3))
        let start = SystemChart.TailStart(of: tail1, at: Fix.at(130.5))
        #expect(chart.series(tail: tail1, unit: .fraction, now: Fix.at(130.5), start: start) == chart.worked.series)
    }

    @Test func `a chart is worked out again for another range, or once its tail first holds a reading`() {
        let empty = SystemChart(range: .lastHour, now: Fix.now, unit: .fraction, stored: .unavailable, tail: .empty)
        #expect(empty.anchor == nil)
        #expect(!empty.isStale(for: .lastHour, hasReading: false))
        #expect(empty.isStale(for: .lastHour, hasReading: true))
        let read = SystemChart(
            range: .lastHour,
            now: Fix.now,
            unit: .fraction,
            stored: .notRead,
            tail: Fix.tail(Fix.readings(from: -3500, to: 139, 0.3))
        )
        #expect(!read.isStale(for: .lastHour, hasReading: true))
        #expect(read.isStale(for: .last7Days, hasReading: true))
    }
}
