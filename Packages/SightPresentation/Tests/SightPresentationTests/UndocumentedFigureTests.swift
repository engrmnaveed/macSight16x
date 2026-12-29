// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import Testing

/// How long a figure of an interface macOS does not document is on its way, when it is given up, and the mean its
/// parts' power is shown as (`docs/decisions.md` #42), each by table and with no feed.
@Suite(.hangCeiling)
struct UndocumentedFigureTests {
    static let now = History.base

    /// A metric whose readings came some seconds before now; `nil` is one that gave nothing.
    static func metric(
        _ unit: VitalUnit,
        _ readings: [(ago: TimeInterval, value: Double?)],
        every interval: TimeInterval = 2,
        gaps: [ObservationGap] = []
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
            series: VitalSeries(readInterval: interval, points: points, gaps: gaps)
        )
    }

    // MARK: - On its way, no reading, given up

    /// A figure's readings, how long its source has been watched, or `nil` while it is not, and what is said of it.
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let watched: TimeInterval?
        let readings: [(ago: TimeInterval, value: Double?)]
        let state: VitalReadingState

        init(
            _ description: String,
            watched: TimeInterval?,
            _ readings: [(ago: TimeInterval, value: Double?)],
            _ state: VitalReadingState
        ) {
            testDescription = description
            self.watched = watched
            self.readings = readings
            self.state = state
        }
    }

    static let cases: [Case] = [
        Case("a figure now", watched: 600, [(1, 58)], .value(58)),
        Case("a figure from a moment before the look", watched: 1, [(3, 58)], .value(58)),
        Case("back after a minute", watched: 600, [(90, 58), (1, 58)], .value(58)),
        Case("impossible from the first", watched: 30, [(3, 4000), (1, 4000)], .value(4000)),
        Case("impossible for 59 seconds", watched: 600, [(59, 58), (1, 4000)], .value(4000)),

        Case("nothing yet", watched: 30.9, [], .notReadYet),
        Case("the first read gave nothing", watched: 5, [(4, nil)], .notReadYet),
        Case("seen again after 4 seconds", watched: 0, [(5, 58)], .notReadYet),
        Case("seen again after a minute", watched: 1, [(61, 58)], .notReadYet),
        Case("seen again, and the read gave nothing", watched: 9, [(41, 58), (3, nil)], .notReadYet),
        Case("gave one, then nothing", watched: 600, [(9, 58), (1, nil)], .notReadYet),
        Case("silent for less than 31 seconds", watched: 600, [(30.9, 58)], .notReadYet),
        Case("not watched yet", watched: nil, [(500, 58)], .notReadYet),
        Case("watched from after now, as when the clock is set back", watched: -3600, [(1, nil)], .notReadYet),

        Case("nothing at all in 31 seconds", watched: 31, [], .noReading(nil)),
        Case("nothing in 31 seconds of reads", watched: 31, [(3, nil), (1, nil)], .noReading(nil)),
        Case("nothing in 31 seconds since a look before", watched: 31, [(40, 58)], .noReading(nil)),
        Case("silent for 31 seconds", watched: 600, [(31, 58)], .noReading(nil)),
        Case("silent for 59 seconds", watched: 600, [(59, 58)], .noReading(nil)),

        Case("nothing in a minute", watched: 60, [], .unavailable(nil)),
        Case("silent for a minute", watched: 600, [(60, 58)], .unavailable(nil)),
        Case("a minute of reads that gave nothing", watched: 600, [(3, nil), (1, nil)], .unavailable(nil)),
        Case("impossible for a minute", watched: 600, [(3, 4000), (1, .infinity)], .unavailable(nil)),
        Case("dated after now", watched: 600, [(-1, 58)], .unavailable(nil)),
    ]

    @Test(arguments: cases)
    func `a figure is on its way for 31 seconds, has no reading then, and is given up after a minute`(row: Case) {
        let read = Self.metric(.celsius, row.readings)
        let since = row.watched.map { Self.now.addingTimeInterval(-$0) }
        let judged = UndocumentedFigure.judged(read, watchedSince: since, at: Self.now)
        #expect(judged.state(at: Self.now) == row.state)
        #expect(judged.unit == .celsius)
        if case .value = row.state {
            #expect(judged == read)
        }
    }

    /// A read that failed leaves a gap, which is no reading for any other source at once.
    @Test func `a figure whose reads fail is on its way as long, and then has the gap's reason`() throws {
        for (watched, state) in [(30.9, VitalReadingState.notReadYet), (31, .noReading(.sourceFailed))] {
            let gap = try #require(ObservationGap(
                from: Self.now.addingTimeInterval(-watched),
                to: Self.now.addingTimeInterval(1),
                reason: .sourceFailed
            ))
            let read = Self.metric(.celsius, [], gaps: [gap])
            let judged = UndocumentedFigure.judged(read, watchedSince: gap.from, at: Self.now)
            #expect(judged.state(at: Self.now) == state)
        }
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

    /// A power's figures, how long its source has been watched, or `nil` while it is not, and their mean.
    struct Mean: CustomTestStringConvertible {
        let testDescription: String
        var watched: TimeInterval? = 600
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
        Mean(
            testDescription: "the last six of the seven there are as one is read",
            readings: [(30, 90), (25, 1), (20, 2), (15, 3), (10, 4), (5, 5), (0, 6)],
            mean: 3.5,
            count: 6
        ),
        Mean(testDescription: "one is too old", readings: [(31, 90), (21, 4), (11, 5), (1, 6)], mean: 5, count: 3),
        Mean(testDescription: "one gave nothing", readings: [(11, 4), (6, nil), (1, 6)], mean: 5, count: 2),
        Mean(testDescription: "the newest gave nothing", readings: [(11, 4), (6, 6), (1, nil)], mean: 5, count: 2),
        Mean(testDescription: "stopped 12 seconds ago", readings: [(17, 4), (12, 6), (2, nil)], mean: 5, count: 2),
        Mean(testDescription: "stopped longer ago", readings: [(17.1, 4), (12.1, 6), (2.1, nil)], mean: nil, count: 0),
        Mean(testDescription: "12 seconds apart", readings: [(13, 4), (1, 6)], mean: 5, count: 2),
        Mean(testDescription: "further apart", readings: [(18.1, 4), (13.1, 4), (1, 6)], mean: 6, count: 1),
        Mean(testDescription: "one cannot be right", readings: [(11, 4), (6, -3), (1, 6)], mean: 5, count: 2),
        Mean(testDescription: "zero is a figure", readings: [(6, 0), (1, 0)], mean: 0, count: 2),
        Mean(testDescription: "none yet", readings: [], mean: nil, count: 0),
        Mean(testDescription: "none that can be right", readings: [(1, 5000)], mean: nil, count: 0),
    ]

    /// What an absence does to a mean.
    static let looks: [Mean] = [
        Mean(testDescription: "no read missed", watched: 1, readings: [(10.9, 4), (5.9, 6)], mean: 5, count: 2),
        Mean(testDescription: "read as it begins", watched: 0, readings: [(10, 4), (5, 5), (0, 6)], mean: 5, count: 3),
        Mean(testDescription: "one missed", watched: 1, readings: [(11, 4), (6, 6)], mean: nil, count: 0),
        Mean(testDescription: "anew", watched: 9, readings: [(25, 4), (20, 4), (8, nil), (3, 8)], mean: 8, count: 1),
        Mean(testDescription: "a figure of a moment ago", watched: 1, readings: [(6.5, 6)], mean: nil, count: 0),
        Mean(testDescription: "not watched yet", watched: nil, readings: [(9, 4), (4, 6)], mean: 5, count: 2),
        Mean(testDescription: "not watched for long", watched: nil, readings: [(10, 4), (5, 6)], mean: nil, count: 0),
        Mean(
            testDescription: "watched from after now, as when the clock is set back",
            watched: -3600,
            readings: [(12, 4), (7, 6)],
            mean: 5,
            count: 2
        ),
    ]

    @Test(arguments: means + looks)
    func `a part's power is the mean of the last six known figures of this look`(row: Mean) {
        let read = Self.metric(.watts, row.readings, every: 5)
        let since = row.watched.map { Self.now.addingTimeInterval(-$0) }
        let (metric, count) = PartPowerAverage(interval: 5, watchedSince: since, now: Self.now).mean(of: read)
        #expect(count == row.count)
        if let mean = row.mean {
            #expect(metric.state(at: Self.now) == .value(mean))
        } else {
            let ofThisLook = read.series.points.filter { $0.time >= since ?? Self.now }
            #expect(metric.series.points == ofThisLook, "it says why there is none, and nothing from before")
        }
    }

    /// The words say how long the means are over, and never more time than was read of any part that has a figure:
    /// where one has fewer than the others, its time is said.
    @Test func `the power never says it is an average over more time than was read`() {
        let count = { (count: Int) in
            Self.metric(.watts, (0 ..< count).reversed().map { (Double($0) * 5 + 1, 6) }, every: 5)
        }
        let average = PartPowerAverage(interval: 5, watchedSince: .distantPast, now: Self.now)
        for processor in 0 ... 12 {
            for memory in 0 ... 12 {
                let power = average.made(processor: count(processor), memory: count(memory), neuralEngine: count(0))
                #expect(power.averagedOverAtMost == 30)
                let read = [processor, memory].filter { $0 > 0 }.map { Double(min($0, 6)) * 5 }
                #expect(power.averagedOver == read.min() ?? 5, "\(processor) and \(memory) figures")
            }
        }
    }

    /// A part that cannot be read stays so, one whose figures have not come is on its way, and the others have theirs.
    @Test func `a part without power does not take the others with it`() {
        let none = VitalMetric(unit: .watts, availability: .unavailable(nil), series: .empty)
        let look = Self.now.addingTimeInterval(-12)
        let power = PartPowerAverage(interval: 5, watchedSince: look, now: Self.now).made(
            processor: Self.metric(.watts, [(6, 5), (1, 7)], every: 5),
            memory: none,
            neuralEngine: Self.metric(.watts, [(6, nil), (1, nil)], every: 5)
        )
        #expect(power.memory == none)
        #expect(power.neuralEngine.state(at: Self.now) == .notReadYet)
        #expect(power.processor.state(at: Self.now) == .value(6))
        #expect(power.averagedOver == 10)
    }
}
