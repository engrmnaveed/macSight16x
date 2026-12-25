// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The second check of the M1-13 review and the lead's rulings on it, E1 to E4 and E6: each follow-up with the input
/// that found it, and a test for each change of the first round that no test caught. Times are seconds from 10:00 on
/// 2 December 2026, UTC; US English puts a narrow no-break space (U+202F) before "AM" and "PM".
@Suite(.hangCeiling)
struct HistoryFollowUpTests {
    typealias Fix = History
    typealias Point = History.Point

    // MARK: E1: the store's value is kept where the sampler knows nothing

    /// The relaunch case: the store knows 10:00 to 10:05 and has recorded through 10:05, and the sampler has one
    /// reading since, at 10:13, that gave nothing, or one that cannot be right, which counts for nothing known. The
    /// store's quarter hour is drawn where its record ends, and the break begins at the sampler's reading, not at
    /// 10:00.
    @Test(arguments: [ChartRange.last7Days, .last30Days], [Observed<Double>.unknown(.notReported), .known(1.5)])
    func `a bucket the store holds in part keeps its value when the sampler knows nothing in it (E1)`(
        range: ChartRange,
        reading: Observed<Double>
    ) {
        let tail = Fix.tail([VitalPoint(time: Fix.at(780), reading: reading)])
        let stored = Fix.storeOver(range, now: 785, tails: [tail], knownUntil: 900, through: 300)
        let history = Fix.history(range, now: 785, stored: stored, tail: tail)
        #expect(Array(Fix.points(history).suffix(2)) == [Point(300, 0.3), Point(780, nil)])
        #expect(Fix.breaks(history) == [[780, 785]])
        #expect(history.note.endsInBreak)
        #expect(Fix.words(history, now: 785).spoken == "No readings since 10:13\u{202F}AM.")
    }

    /// Where the rulings pull against each other: the store's value is kept (E1), and the sampler read nothing known
    /// from 10:02 and stopped at 10:06, so a break begins there. The store's quarter hour would sit at its midpoint,
    /// 10:07:30, inside that break; it is drawn where the break begins instead (E3), so the line and the words agree.
    @Test func `the store's kept value is never drawn inside the break that follows it (E1)`() {
        let tail = Fix.tail((120 ... 360).map { Fix.unknownPoint(Double($0)) })
        let stored = Fix.storeOver(.last7Days, now: 840, tails: [tail], knownUntil: 900, through: 600)
        let history = Fix.history(.last7Days, now: 840, stored: stored, tail: tail)
        #expect(Array(Fix.points(history).suffix(2)) == [Point(360, 0.3), Point(360, nil)])
        #expect(Fix.breaks(history) == [[360, 840]])
        #expect(Fix.words(history, now: 840).spoken == "No readings since 10:06\u{202F}AM.")
    }

    // MARK: E2: the value held to now is the newest reading's

    /// The minute in progress holds readings of 0.2, 0.2, 0.4 and 0.8: a mean of 0.4, as is the quarter hour's. The
    /// bucket's mean is drawn, and the line is held to now at the newest reading's 0.8, never at the mean.
    @Test(arguments: [ChartRange.last24Hours, .last7Days, .last30Days])
    func `the value held to now is the newest reading's, not the bucket's mean (E2)`(range: ChartRange) throws {
        let newest = [Fix.point(120, 0.2), Fix.point(121, 0.2), Fix.point(122, 0.4), Fix.point(123, 0.8)]
        let tail = Fix.tail(Fix.readings(from: -3000, to: 119, 0.4) + newest)
        let stored = Fix.storeOver(range, now: 124, tails: [tail], knownUntil: -3000, through: -3000)
        let history = Fix.history(range, now: 124, stored: stored, tail: tail)
        let mean = Fix.points(history).first { $0.seconds == 123 }?.value
        #expect(mean.map { abs($0 - 0.4) < 1e-12 } == true, "the bucket's mean is drawn")
        #expect(Fix.points(history).last == Point(123, 0.8))
        #expect(history.series.readInterval == 1)
        let metric = VitalMetric(unit: .fraction, availability: .available, series: history.series)
        let held = try #require(metric.lines(in: range.window(endingAt: Fix.at(124))).last?.last)
        #expect(held.time == Fix.at(124))
        #expect(held.value == 0.8)
    }

    /// A store's bucket drawn at the very time of the sampler's newest reading is not that reading: the store kept
    /// the minute from 10:00, recorded whole with a mean of 0.5, at its midpoint, where a source read once a minute
    /// last read 0.9. Its mean is not held to now.
    @Test func `a store bucket at the newest reading's time is not held (E2)`() {
        let tail = Fix.tail([Fix.point(30, 0.9)], interval: 60, slowest: 60)
        let stored = Fix.stored(
            .minute,
            Fix.buckets(from: -60, .minute, [Fix.summary(0.4), Fix.summary(0.5)]),
            through: 60
        )
        let history = Fix.history(.last24Hours, now: 70, stored: stored, tail: tail)
        #expect(Fix.points(history).last == Point(30, 0.5))
        #expect(history.series.readInterval == nil)
        #expect(Fix.lines(history, .last24Hours, now: Fix.at(70)).last?.last == 30)
    }

    // MARK: E3: no point before the first reading, nor inside a break

    /// Launched at 10:12, no store, seen at 7 d: the quarter hour's midpoint, 10:07:30, is before the first reading,
    /// and the caption says since 10:12. The point is drawn at the first reading.
    @Test func `a partly read bucket is drawn no earlier than its first reading (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 720, to: 1199, 0.5))
        let history = Fix.history(.last7Days, now: 1200, stored: .unavailable, tail: tail)
        #expect(Fix.points(history).first == Point(720, 0.5))
        #expect(history.note.missingHistory == MissingHistory(reason: .notOpen, shown: .since(Fix.at(720))))
    }

    /// The same launch with the store recorded through 9:00: the words read "from 9:00 AM to 10:12 AM", and the
    /// first quarter hour of the sampler's is drawn where that break ends, not inside it.
    @Test func `a bucket that ends a break is drawn where the break ends (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 720, to: 1199, 0.5))
        let stored = Fix.storeOver(.last7Days, now: 1200, tails: [tail], knownUntil: -3600, through: -3600)
        let history = Fix.history(.last7Days, now: 1200, stored: stored, tail: tail)
        #expect(Fix.breaks(history).last == [-3600, 720])
        let known = Fix.points(history).filter { $0.value != nil }
        #expect(Array(known.suffix(2)) == [Point(720, 0.5), Point(1199, 0.5)])
        #expect(Fix.words(history, now: 1200).spoken?.hasSuffix(
            "No readings from 9:00\u{202F}AM to 10:12\u{202F}AM."
        ) == true)
    }

    /// The store recorded the quarter hour from 10:00 whole, and the sampler's newest reading in it, at 10:05, gave
    /// nothing. The break goes on from 10:05, so the store's quarter hour is drawn there, not inside the break at its
    /// midpoint, 10:07:30.
    @Test func `a store bucket is never drawn inside the break that follows it (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 120, to: 299, 0.5) + [Fix.unknownPoint(300)])
        let stored = Fix.storeOver(.last7Days, now: 1000, tails: [tail], knownUntil: 900, through: 960)
        let history = Fix.history(.last7Days, now: 1000, stored: stored, tail: tail)
        #expect(Array(Fix.points(history).suffix(2)) == [Point(300, 0.3), Point(300, nil)])
        #expect(Fix.breaks(history) == [[300, 1000]])
        #expect(Fix.words(history, now: 1000).spoken == "No readings since 10:05\u{202F}AM.")
    }

    // MARK: E4: a source that simply stops

    /// Read every second until 10:40, then not at all, with no gap and no failed reading. By C2's rule, a stretch from
    /// the last reading to now of twice the slowest interval or more is a break that goes on until now.
    @Test(arguments: ChartRange.allCases)
    func `a source that simply stops is a break until now (E4)`(range: ChartRange) {
        let tail = Fix.tail(Fix.readings(from: -700, to: 2400, 0.5))
        let stored = Fix.storeOver(range, now: 3000, tails: [tail], knownUntil: -720, through: 2940)
        let history = Fix.history(range, now: 3000, stored: stored, tail: tail)
        #expect(Fix.breaks(history) == [[2400, 3000]])
        #expect(history.note.endsInBreak)
        #expect(Fix.words(history, now: 3000).spoken == "No readings since 10:40\u{202F}AM.")
        #expect(history.series.readInterval == nil, "nothing is held across the break")
    }

    /// The trailing stretch is judged as the stretch between two readings is: twice the slowest interval is a break,
    /// a little less is not.
    @Test func `the trailing stretch breaks at exactly twice the slowest interval (E4)`() {
        let stopped = Fix.tail(Fix.readings(from: -3500, to: 130, 0.5))
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: stopped)
        #expect(Fix.breaks(history) == [[130, 140]])
        #expect(Fix.words(history, now: 140).spoken == "No readings since 10:02\u{202F}AM.")
        let late = Fix.tail(Fix.readings(from: -3500, to: 130, 0.5) + [Fix.point(130.5, 0.5)])
        #expect(Fix.breaks(Fix.history(.lastHour, now: 140, stored: .notRead, tail: late)).isEmpty)
    }

    /// A stretch after the last reading that a gap already marks needs nothing more: the gap's break goes on, and the
    /// series gains no point.
    @Test func `a source whose silence a gap marks is broken once, from the gap (E4)`() {
        let readings = Fix.readings(from: -3500, to: 100, 0.5)
        let tail = Fix.tail(readings, gaps: [Fix.gap(101, 400)])
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history) == [[101, 140]])
        #expect(history.series.points == readings)
    }

    // MARK: E6: the first round's surviving mutations

    /// C2 at 1 h: two readings exactly twice the slowest interval apart have a break between them; a little closer,
    /// none. Pins the threshold, which three times the interval would pass unnoticed.
    @Test func `two readings exactly twice the slowest interval apart break the hour`() {
        let apart = Fix.tail(Fix.readings(from: -3500, to: 50, 0.5) + Fix.readings(from: 60, to: 139, 0.5))
        #expect(Fix.breaks(Fix.history(.lastHour, now: 140, stored: .notRead, tail: apart)) == [[50, 60]])
        let closer = Fix.tail(Fix.readings(from: -3500, to: 50, 0.5) + Fix.readings(from: 59.5, to: 139.5, 0.5))
        #expect(Fix.breaks(Fix.history(.lastHour, now: 140, stored: .notRead, tail: closer)).isEmpty)
    }

    /// A newest reading at now that gave nothing opens a break of no length, which the window clips away. The line
    /// does not end in a break then, so the earlier break is read with its length, never as "since".
    @Test func `a break clipped to nothing at now is not the one the line ends in`() {
        let tail = Fix.tail(
            Fix.readings(from: -3500, to: 9, 0.5) + [Fix.unknownPoint(10)] + Fix.readings(from: 11, to: 139, 0.5)
                + [Fix.unknownPoint(140)]
        )
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history) == [[10, 11]])
        #expect(history.note.endsInBreak == false)
        #expect(Fix.words(history, now: 140).spoken == "No readings for 1 second at 10:00\u{202F}AM.")
    }

    /// At 24 h and longer, as at 1 h, a newest reading that is known but cannot be right is an unknown point: the line
    /// is not held across it, and the break it opens goes on.
    @Test(arguments: [ChartRange.last24Hours, .last7Days, .last30Days])
    func `a newest reading that cannot be right is unknown at every range`(range: ChartRange) {
        let tail = Fix.tail(Fix.readings(from: -3000, to: 138, 0.5) + [Fix.point(139, 1.5)])
        let stored = Fix.storeOver(range, now: 140, tails: [tail], knownUntil: -3000, through: -3000)
        let history = Fix.history(range, now: 140, stored: stored, tail: tail)
        #expect(Fix.points(history).last == Point(139, nil))
        #expect(history.note.endsInBreak)
        #expect(Fix.words(history, now: 140).spoken == "No readings since 10:02\u{202F}AM.")
        #expect(Fix.lines(history, range, now: Fix.at(140)).last?.last == 138)
    }
}
