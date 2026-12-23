// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import SightUI
import Testing

/// What the three power rows say second by second when the power stops coming while someone looks at System at 4×: a
/// mean stands for two of the source's intervals and two seconds, 12 seconds, and never goes on over a longer stop
/// (`PartPowerAverage`). The power is read as the live source is (`SensorReads`).
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct PartPowerStopsTests {
    typealias Row = SystemSensorsLookTests.Row

    /// A stop after the figure of second 40, and by hand the seconds of the figures each mean is made of.
    struct Stop: CustomTestStringConvertible {
        let testDescription: String

        /// The seconds in which a read gives nothing.
        let missing: ClosedRange<Int>

        /// Each mean through its last second, from where the one before it ends. With no figures there is none. "Now"
        /// is half a second after a second's reads, so at 52 the figure of 40 is 12.5 seconds old.
        let means: [(through: Int, of: [Int])]

        func figures(at second: Int) -> [Int] {
            means.first { second <= $0.through }?.of ?? []
        }

        /// What a row says at a second. Where there is no mean, the last figure is that of second 40.
        func state(of row: Row, at second: Int) -> VitalReadingState {
            let figures = figures(at: second)
            guard figures.isEmpty else {
                return .value(figures.map(row.value).reduce(0, +) / Double(figures.count))
            }
            return switch second - 40 {
            case ..<31: .notReadYet
            case ..<60: .noReading(nil)
            default: .unavailable(nil)
            }
        }
    }

    nonisolated static let stops = [
        Stop(testDescription: "for good", missing: 41 ... 1000, means: [
            (45, [15, 20, 25, 30, 35, 40]),
            (50, [20, 25, 30, 35, 40]),
            (51, [25, 30, 35, 40]),
            (101, []),
        ]),
        Stop(testDescription: "for 20 seconds", missing: 41 ... 59, means: [
            (45, [15, 20, 25, 30, 35, 40]),
            (50, [20, 25, 30, 35, 40]),
            (51, [25, 30, 35, 40]),
            (59, []),
            (64, [60]),
            (69, [60, 65]),
            (74, [60, 65, 70]),
            (79, [60, 65, 70, 75]),
            (84, [60, 65, 70, 75, 80]),
            (85, [60, 65, 70, 75, 80, 85]),
        ]),
        Stop(testDescription: "for two reads", missing: 41 ... 54, means: [
            (45, [15, 20, 25, 30, 35, 40]),
            (50, [20, 25, 30, 35, 40]),
            (51, [25, 30, 35, 40]),
            (54, []),
            (59, [55]),
            (64, [55, 60]),
        ]),
        Stop(testDescription: "for one read, over which the mean goes on", missing: 41 ... 49, means: [
            (45, [15, 20, 25, 30, 35, 40]),
            (49, [20, 25, 30, 35, 40]),
            (50, [20, 25, 30, 35, 40, 50]),
            (54, [25, 30, 35, 40, 50]),
            (55, [25, 30, 35, 40, 50, 55]),
            (59, [30, 35, 40, 50, 55]),
            (60, [30, 35, 40, 50, 55, 60]),
            (64, [35, 40, 50, 55, 60]),
        ]),
    ]

    @Test(arguments: stops)
    func `a power that stops has its mean for 12 seconds, and begins anew after more`(stop: Stop) async throws {
        let world = await SystemSensorsLookTests.shown(SystemSensorsLookTests.values(missing: stop.missing))
        await SystemSensorsLookTests.run(world, from: 1, through: 40)
        for second in try 41 ... #require(stop.means.last).through {
            await world.wakeup(at: TimeInterval(second))
            let overview = try #require(world.overview)
            for row in Row.powers {
                let state = row.metric(in: overview)?.state(at: overview.now)
                #expect(state == stop.state(of: row, at: second), "\(row) at \(second) s")
            }
            let count = stop.figures(at: second).count
            if count > 0 {
                #expect(overview.sensors?.power?.averagedOver == Double(count) * 5, "at \(second) s")
            }
        }
    }
}
