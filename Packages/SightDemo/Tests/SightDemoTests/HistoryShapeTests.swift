// SPDX-License-Identifier: Apache-2.0

@testable import SightDemo
import Testing

struct HistoryShapeTests {
    /// Every shape the sample vitals use.
    static let shapes: [(name: String, shape: HistoryShape)] = [
        ("processor", SampleHistory.processor), ("load", SampleHistory.load),
        ("memoryInUse", SampleHistory.memoryInUse), ("memoryCompressed", SampleHistory.memoryCompressed),
        ("memoryFree", SampleHistory.memoryFree), ("received", SampleHistory.received), ("sent", SampleHistory.sent),
        ("loopback", SampleHistory.loopback), ("driveRead", SampleHistory.driveRead),
        ("driveWrite", SampleHistory.driveWrite), ("freeSpace", SampleHistory.freeSpace),
    ]

    /// The seconds before "now" that the hour begins at, and the longest history there is: 32 days.
    static let seam = 3600
    static let reach = 32 * 86400

    @Test func `every shape is 1 where the hour begins`() {
        for (name, shape) in Self.shapes {
            #expect(abs(shape.factor(secondsBeforeNow: Self.seam) - 1) < 1e-9, "\(name)")
            // And close to it for the half hour before it, where the rhythm only ramps and nothing bursts.
            for seconds in stride(from: Self.seam, through: Self.seam + HistoryShape.burstFree, by: 60) {
                #expect(abs(shape.factor(secondsBeforeNow: seconds) - 1) < 0.2, "\(name) at \(seconds)")
            }
        }
    }

    @Test func `a factor is never negative, a number, or beyond what the figures can take`() {
        for (name, shape) in Self.shapes {
            for seconds in stride(from: Self.seam, through: Self.reach, by: 97) {
                let factor = shape.factor(secondsBeforeNow: seconds)
                #expect(factor.isFinite && factor >= 0, "\(name) at \(seconds)")
                // The most the busiest hour, the busiest day and the largest burst make of it.
                #expect(factor < 1000, "\(name) at \(seconds)")
            }
        }
    }

    @Test func `a shape without bursts moves smoothly: no step of a minute is larger than a tenth`() {
        let steady = Self.shapes.filter { $0.shape.burst == nil }
        #expect(steady.count >= 4)
        for (name, shape) in steady {
            var previous = shape.factor(secondsBeforeNow: Self.seam)
            for seconds in stride(from: Self.seam + 60, through: Self.reach, by: 60) {
                let factor = shape.factor(secondsBeforeNow: seconds)
                #expect(abs(factor - previous) <= 0.1 * max(factor, previous, 0.1), "\(name) at \(seconds)")
                previous = factor
            }
        }
    }

    @Test func `where a day turns into the next, the weekend and the day's own variation turn with it, in a line`() {
        let shape = HistoryShape(seed: 5, weekend: 0.5, dayVariation: 0.4)
        // Midnight before each of the thirty days: no step, whatever the day is.
        for day in 1 ... 30 {
            let midnight = SampleDay.now - (-day * 86400)
            var previous = shape.factor(secondsBeforeNow: midnight - 3600)
            for seconds in stride(from: midnight - 3600 + 60, through: midnight + 3600, by: 60) {
                let factor = shape.factor(secondsBeforeNow: seconds)
                #expect(abs(factor - previous) < 0.02, "day \(day) at \(seconds)")
                previous = factor
            }
        }
    }

    @Test func `weekends are Saturday and Sunday of a week whose sample day is a Wednesday`() {
        // Day 0 is Wednesday, so 1 is Thursday, 3 is Saturday, 4 is Sunday, -3 is Sunday and -4 is Saturday.
        #expect([0, 1, 2, -1, -2, -5, -6, -7, -8, -9, 5, 6, 7, 8, 9].allSatisfy { !HistoryShape.isWeekend($0) })
        #expect([3, 4, -3, -4, 10, 11, -10, -11, -17, -18, -24, -25].allSatisfy { HistoryShape.isWeekend($0) })
    }

    @Test func `a weekend keeps the share of a working day it was given, away from midnight`() {
        let shape = HistoryShape(seed: 5, weekend: 0.5)
        // Noon on Saturday, 4 days before the sample day, and noon on Friday, 5 days before it.
        let saturday = SampleDay.now - (SampleDay.at(12, 0) - 4 * 86400)
        let friday = SampleDay.now - (SampleDay.at(12, 0) - 5 * 86400)
        #expect(abs(shape.factor(secondsBeforeNow: saturday) - 0.5) < 1e-12)
        #expect(abs(shape.factor(secondsBeforeNow: friday) - 1) < 1e-12)
    }

    @Test func `a burst never falls in the half hour before the hour, and does come`() {
        let shape = HistoryShape(seed: 3, burst: .init(chance: 0.5, size: 10))
        for seconds in Self.seam ... Self.seam + HistoryShape.burstFree {
            #expect(shape.factor(secondsBeforeNow: seconds) == 1)
        }
        let later = stride(from: Self.seam + 3 * 3600, through: Self.reach, by: 300)
            .map { shape.factor(secondsBeforeNow: $0) }
        #expect(later.allSatisfy { $0 >= 1 && $0 <= 11 })
        #expect(later.count(where: { $0 > 2 }) > later.count / 4)
        #expect(later.count(where: { $0 == 1 }) > later.count / 4)
    }

    @Test func `a trend is a line between its points, held beyond them, and 1 at the hour`() {
        let shape = HistoryShape(seed: 1, trend: [(0, 1), (10, 1.5), (20, 1.2)])
        let day = 86400
        // Normalized to the hour's start, which is a twenty-fourth of a day before now.
        let start = 1 + 0.5 * (3600.0 / 86400) / 10
        #expect(abs(shape.factor(secondsBeforeNow: Self.seam) - 1) < 1e-12)
        #expect(abs(shape.factor(secondsBeforeNow: 10 * day) - 1.5 / start) < 1e-12)
        #expect(abs(shape.factor(secondsBeforeNow: 15 * day) - 1.35 / start) < 1e-12)
        #expect(abs(shape.factor(secondsBeforeNow: 40 * day) - 1.2 / start) < 1e-12)
    }

    @Test func `the same shape gives the same factors, and a seed of its own gives its own`() {
        let one = HistoryShape(seed: 1, dayVariation: 0.3, burst: .init(chance: 0.3, size: 5))
        let again = HistoryShape(seed: 1, dayVariation: 0.3, burst: .init(chance: 0.3, size: 5))
        let other = HistoryShape(seed: 2, dayVariation: 0.3, burst: .init(chance: 0.3, size: 5))
        let seconds = Array(stride(from: Self.seam + 1, through: Self.reach, by: 1013))
        #expect(seconds.allSatisfy { one.factor(secondsBeforeNow: $0) == again.factor(secondsBeforeNow: $0) })
        #expect(seconds.count(where: { one.factor(secondsBeforeNow: $0) != other.factor(secondsBeforeNow: $0) })
            > seconds.count / 2)
    }

    @Test func `a curve with a shape moves only what is older than the hour`() {
        let shape = HistoryShape(seed: 1, daily: [(0, 0.5), (SampleDay.at(9, 2), 1), (86400, 3)])
        let plain = VitalsCurve(seed: 4, ripple: .absolute(1), [(SampleDay.at(9, 2), 10), (SampleDay.now, 20)])
        let shaped = VitalsCurve(
            seed: 4,
            ripple: .absolute(1),
            shape: shape,
            [(SampleDay.at(9, 2), 10), (SampleDay.now, 20)]
        )
        for seconds in 0 ... 3600 {
            #expect(plain.value(secondsBeforeNow: seconds) == shaped.value(secondsBeforeNow: seconds))
        }
        #expect(shaped.value(secondsBeforeNow: 3601) != plain.value(secondsBeforeNow: 3601))
        // At 04:02, five hours before the hour begins, the rhythm is at 0.72 of its value there, and the ripple is
        // within 1 of the line.
        let early = shaped.value(secondsBeforeNow: SampleDay.now - SampleDay.at(4, 2))
        #expect(early > 6 && early < 8.5)
    }
}
