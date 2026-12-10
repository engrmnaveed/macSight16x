// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a System chart draws, over seeded random series at every range (`SystemChartGeometry`).
struct SystemChartPropertyTests {
    private let now = SystemSamples.now
    private let size = CGSize(width: 276, height: 56)

    private func at(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(seconds)
    }

    /// A generator of the same numbers every run.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    /// One random series: readings that share a time, unknown readings, values that cannot be right, gaps, and a record
    /// that may begin late.
    private struct World {
        var points: [VitalPoint] = []
        var gaps: [ObservationGap] = []
        var interval: TimeInterval?

        /// How many of its readings are known and can be right.
        var knownReadings: Int {
            points.filter {
                if case let .known(value) = $0.reading {
                    return VitalUnit.fraction.value(of: value) != nil
                }
                return false
            }.count
        }
    }

    private func world(_ range: ChartRange, _ random: inout Generator) -> World {
        var world = World()
        var time = -range.duration * Double.random(in: 0.2 ... 1.2, using: &random)
        for _ in 0 ..< Int.random(in: 0 ... 120, using: &random) {
            time += range.duration * Double.random(in: 0 ... 0.02, using: &random)
            guard time <= 0 else { break }
            let reading: Observed<Double> = switch Int.random(in: 0 ..< 10, using: &random) {
            case 0: .unknown(.notReported)
            case 1: .known(-1)
            case 2: .known(.nan)
            default: .known(Double.random(in: 0 ... 1, using: &random))
            }
            world.points.append(VitalPoint(time: at(time), reading: reading))
            if Int.random(in: 0 ..< 6, using: &random) == 0 {
                // A second reading at the same time, as a bucket's value and the newest reading are.
                world.points.append(VitalPoint(
                    time: at(time),
                    reading: .known(Double.random(in: 0 ... 1, using: &random))
                ))
            }
        }
        world.gaps = (0 ..< Int.random(in: 0 ... 2, using: &random)).compactMap { _ -> ObservationGap? in
            let start = -range.duration * Double.random(in: 0 ... 1, using: &random)
            return ObservationGap(from: at(start), to: at(start + 600), reason: .sourceFailed)
        }
        world.interval = Bool.random(using: &random) ? range.duration / 720 : nil
        return world
    }

    private func draw(_ world: World, _ range: ChartRange) -> [[CGPoint]] {
        let metric = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: world.interval, points: world.points, gaps: world.gaps)
        )
        return SystemChartGeometry.lines(
            of: metric,
            in: range.window(endingAt: now),
            scale: .fraction,
            size: size,
            columns: 553
        )
    }

    /// 2,000 random series at every range: every point is finite and inside the chart, a line's points run left to
    /// right and no two share an x, and there are no more points than readings that were known (and the two a line
    /// may add where it is cut at the window's edge and held to now).
    @Test(arguments: ChartRange.allCases)
    func `whatever the series, the drawing keeps its rules`(range: ChartRange) {
        var random = Generator(state: UInt64(range.duration))
        for _ in 0 ..< 500 {
            let world = world(range, &random)
            let drawn = draw(world, range)
            #expect(drawn.reduce(0) { $0 + $1.count } <= world.knownReadings + 2 * drawn.count, "\(range)")
            for line in drawn {
                #expect(!line.isEmpty)
                for point in line {
                    #expect(point.x.isFinite && point.y.isFinite)
                    #expect(point.x >= 0 && point.x <= size.width)
                    #expect(point.y >= 0 && point.y <= size.height)
                }
                for (before, after) in zip(line, line.dropFirst()) {
                    #expect(after.x > before.x, "\(range): two points share x = \(before.x)")
                }
            }
        }
    }
}
