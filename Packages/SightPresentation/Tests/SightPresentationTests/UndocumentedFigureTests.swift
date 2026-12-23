// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import Testing

/// When a figure of an interface macOS does not document is given up, and the mean its parts' power is shown as
/// (`docs/decisions.md` #42), each by table and with no feed.
struct UndocumentedFigureTests {
    static let now = History.base

    /// A metric whose readings came some seconds before now; `nil` is one that gave nothing.
    static func metric(
        _ unit: VitalUnit,
        _ readings: [(ago: TimeInterval, value: Double?)],
        every interval: TimeInterval = 2
    ) -> VitalMetric {
        let points = readings.map { ago, value in
            VitalPoint(
                time: now.addingTimeInterval(-ago),
                reading: value.map { .known($0) } ?? .unknown(.notReported)
            )
        }
        return VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: interval, points: points)
        )
    }

    // MARK: - Given up

    /// A figure's readings, and how long its source has been watched, or `nil` while it is not.
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let watched: TimeInterval?
        let readings: [(ago: TimeInterval, value: Double?)]

        init(_ description: String, watched: TimeInterval?, _ readings: [(ago: TimeInterval, value: Double?)]) {
            testDescription = description
            self.watched = watched
            self.readings = readings
        }

        /// The figure as read, and as judged.
        var figures: (read: VitalMetric, judged: VitalMetric) {
            let read = metric(.celsius, readings)
            let since = watched.map { now.addingTimeInterval(-$0) }
            return (read, UndocumentedFigure.judged(read, watchedSince: since, at: now))
        }
    }

    @Test(arguments: [
        Case("a figure now", watched: 600, [(1, 58)]),
        Case("nothing yet", watched: 59, []),
        Case("silent for 59 seconds", watched: 600, [(59, 58)]),
        Case("gave one, then nothing", watched: 600, [(9, 58), (1, nil)]),
        Case("impossible from the first", watched: 30, [(3, 4000), (1, 4000)]),
        Case("back after a minute", watched: 600, [(90, 58), (1, 58)]),
        Case("not watched", watched: nil, [(500, 58)]),
        Case("seen again a moment ago", watched: 1, [(500, 58)]),
        Case("watched from after now, as when the clock is set back", watched: -3600, []),
    ])
    func `a figure is waited for a minute on screen`(row: Case) {
        #expect(row.figures.judged == row.figures.read)
    }

    @Test(arguments: [
        Case("nothing in a minute", watched: 60, []),
        Case("silent for a minute", watched: 600, [(60, 58)]),
        Case("gives nothing", watched: 600, [(3, nil), (1, nil)]),
        Case("impossible", watched: 600, [(3, 4000), (1, .infinity)]),
        Case("dated after now", watched: 600, [(-1, 58)]),
    ])
    func `a figure is given up after a minute on screen without one that can be right`(row: Case) {
        #expect(row.figures.judged == VitalMetric(unit: .celsius, availability: .unavailable(nil), series: .empty))
    }

    /// Why a source cannot read, and that it has not answered, are its own to say.
    @Test func `a figure that is not available is left as its source says`() {
        for availability in [VitalAvailability.notAnsweredYet, .unavailable(.notOnThisMac), .unavailable(nil)] {
            let read = VitalMetric(unit: .fraction, availability: availability, series: .empty)
            let judged = UndocumentedFigure.judged(read, watchedSince: .distantPast, at: Self.now)
            #expect(judged == read)
        }
    }

    // MARK: - The parts' power

    struct Mean: CustomTestStringConvertible {
        let testDescription: String
        let readings: [(ago: TimeInterval, value: Double?)]
        let mean: Double?
        let count: Int
    }

    static let means: [Mean] = [
        Mean(testDescription: "one", readings: [(1, 6)], mean: 6, count: 1),
        Mean(testDescription: "two", readings: [(6, 5), (1, 7)], mean: 6, count: 2),
        Mean(
            testDescription: "the last six",
            readings: [(31, 90), (26, 1), (21, 2), (16, 3), (11, 4), (6, 5), (1, 6)],
            mean: 3.5,
            count: 6
        ),
        Mean(testDescription: "just before the next", readings: [(30.9, 4), (25.9, 6)], mean: 5, count: 2),
        Mean(testDescription: "too old", readings: [(31, 4), (1, 6)], mean: 6, count: 1),
        Mean(testDescription: "one gave nothing", readings: [(11, 4), (6, nil), (1, 6)], mean: 5, count: 2),
        Mean(testDescription: "the newest gave nothing", readings: [(11, 4), (6, 6), (1, nil)], mean: 5, count: 2),
        Mean(testDescription: "one cannot be right", readings: [(11, 4), (6, -3), (1, 6)], mean: 5, count: 2),
        Mean(testDescription: "zero is a figure", readings: [(6, 0), (1, 0)], mean: 0, count: 2),
        Mean(testDescription: "none yet", readings: [], mean: nil, count: 0),
        Mean(testDescription: "none that can be right", readings: [(1, 5000)], mean: nil, count: 0),
    ]

    @Test(arguments: means)
    func `a part's power is the mean of its last six known figures`(row: Mean) {
        let read = Self.metric(.watts, row.readings, every: 5)
        let (metric, count) = PartPowerAverage.mean(of: read, interval: 5, at: Self.now)
        #expect(count == row.count)
        if let mean = row.mean {
            #expect(metric.state(at: Self.now) == .value(mean))
        } else {
            #expect(metric == read, "it says why there is none")
        }
    }

    /// The words say how long the means are over, and never more time than was read of any part that has a figure:
    /// where one has fewer than the others, its time is said.
    @Test func `the power never says it is an average over more time than was read`() {
        let count = { (count: Int) in
            Self.metric(.watts, (0 ..< count).reversed().map { (Double($0) * 5 + 1, 6) }, every: 5)
        }
        for processor in 0 ... 12 {
            for memory in 0 ... 12 {
                let power = PartPowerAverage.made(
                    processor: count(processor),
                    memory: count(memory),
                    neuralEngine: count(0),
                    interval: 5,
                    at: Self.now
                )
                #expect(power.averagedOverAtMost == 30)
                let read = [processor, memory].filter { $0 > 0 }.map { Double(min($0, 6)) * 5 }
                #expect(power.averagedOver == read.min() ?? 5, "\(processor) and \(memory) figures")
            }
        }
    }

    /// A part that cannot be read stays so, and the others have their figures.
    @Test func `a part without power does not take the others with it`() {
        let none = VitalMetric(unit: .watts, availability: .unavailable(nil), series: .empty)
        let read = Self.metric(.watts, [(6, 5), (1, 7)], every: 5)
        let power = PartPowerAverage.made(processor: read, memory: none, neuralEngine: read, interval: 5, at: Self.now)
        #expect(power.memory == none)
        #expect(power.processor.state(at: Self.now) == .value(6))
        #expect(power.averagedOver == 10)
    }
}
