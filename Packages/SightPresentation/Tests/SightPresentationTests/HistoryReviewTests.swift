// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The independent review's reproductions R1 to R10 of pull request 71, each with the outcome the lead's rulings C1 to
/// C10 give it. Times are seconds from 10:00 on 2 December 2026, UTC; US English puts a narrow no-break space (U+202F)
/// before "AM" and "PM".
@Suite(.hangCeiling)
struct HistoryReviewTests {
    typealias Fix = History
    typealias Point = History.Point

    /// Whether every valid reading of a tail is drawn, by a known point in its bucket.
    private static func everyReadingDrawn(
        _ history: HistorySeries,
        _ tail: HistoryTail,
        now: TimeInterval,
        resolution: HistoryResolution
    ) -> Bool {
        let known = history.series.points.filter {
            if case .known = $0.reading {
                true
            } else {
                false
            }
        }
        return Fix.validReadings(tail, now: now).allSatisfy { reading in
            let start = resolution.bucketStart(containing: reading.time)
            let end = start.addingTimeInterval(resolution.interval)
            return known.contains { $0.time >= start && $0.time <= end }
        }
    }

    // MARK: C1: the sampler's readings are never dropped for a store that has not recorded them

    /// R1: launched at 10:03, the store still in its quiet fifteen minutes (recorded through 9:00). Every range draws
    /// the sampler's readings since 10:03, and the break before them ends at 10:03, not at now.
    @Test(arguments: [ChartRange.last24Hours, .last7Days, .last30Days])
    func `after a launch the sampler's readings are drawn (R1)`(range: ChartRange) {
        for now in [780.0, 1200] {
            let tail = Fix.tail(Fix.readings(from: 180, to: now - 1, 0.5))
            let stored = Fix.storeOver(range, now: now, tails: [tail], knownUntil: -3600, through: -3600)
            let history = Fix.history(range, now: now, stored: stored, tail: tail)
            #expect(Fix.points(history).last == Point(now - 1, 0.5), "\(range) at \(now)")
            let resolution = HistorySeries.resolution(for: range)
            #expect(Self.everyReadingDrawn(history, tail, now: now, resolution: resolution), "\(range) at \(now)")
            #expect(Fix.breaks(history).last == [-3600, 180], "\(range) at \(now)")
            #expect(history.note.endsInBreak == false)
            #expect(Fix.words(history, now: now).spoken?.hasSuffix(
                "No readings from 9:00\u{202F}AM to 10:03\u{202F}AM."
            ) == true, "\(range) at \(now)")
            #expect(Fix.lines(history, range, now: Fix.at(now)).last?.last == now, "held to now")
        }
    }

    /// R1b: a first run: the store is open and holds nothing for the metric. The chart draws the sampler's readings
    /// and says "Recorded since" the first of them.
    @Test func `a store with nothing for the metric still shows the sampler's readings (R1b)`() {
        let tail = Fix.tail(Fix.readings(from: 180, to: 779, 0.5))
        let stored = Fix.storeOver(.last7Days, now: 780, tails: [tail], knownUntil: -1e12, through: nil)
        let history = Fix.history(.last7Days, now: 780, stored: stored, tail: tail)
        #expect(Fix.points(history) == [Point(779, 0.5)])
        #expect(history.note.recordedSince == Fix.at(180))
        #expect(Fix.breaks(history).isEmpty)
        #expect(Fix.words(history, now: 780).caption == "Recorded since 10:03\u{202F}AM")
    }

    /// R8: a source read every five minutes, first run, the store recorded through 10:08 with one quarter it has not
    /// recorded whole. The sampler's open gap is kept, so nothing is held across it, and the words say it goes on.
    @Test func `the sampler's open gap is kept at every range (R8)`() {
        let tail = Fix.tail(
            [Fix.point(2, 0.4), Fix.point(302, 0.6)],
            gaps: [Fix.gap(480, 900)],
            interval: 300,
            slowest: 300
        )
        let request = HistorySeries.request(for: .last7Days, now: Fix.at(600), tails: [tail])
        let buckets = (request.map { HistoryResolution.quarterHour.bucketStarts(covering: $0.range) } ?? []).map {
            HistoryBucket(start: $0, content: Fix.seconds($0) == 0 ? Fix.summary(0.5) : Fix.unknown)
        }
        let stored = Fix.stored(.quarterHour, buckets, through: 480)
        let history = Fix.history(.last7Days, now: 600, stored: stored, tail: tail)
        #expect(Fix.points(history) == [Point(302, 0.5)])
        #expect(history.series.gaps == [Fix.gap(480, 900)])
        let metric = VitalMetric(unit: .fraction, availability: .available, series: history.series)
        #expect(metric.state(at: Fix.at(600)) == .noReading(.sourceFailed))
        #expect(history.note.endsInBreak)
        #expect(Fix.words(history, now: 600).spoken == "No readings since 10:08\u{202F}AM.")
        #expect(history.note.recordedSince == Fix.at(2))
    }

    // MARK: C2: the hour breaks where nothing was read

    /// R2: reads every 5 seconds until 10:10, none until 10:30 and no gap. The hour breaks there, with words, as the
    /// day does at its minutes' edges.
    @Test func `the hour breaks across a stretch nobody read (R2)`() {
        let tail = Fix.tail(
            Fix.readings(from: -95, to: 600, every: 5, 0.5) + Fix.readings(from: 1800, to: 3495, every: 5, 0.5),
            interval: 5
        )
        let hour = Fix.history(.lastHour, now: 3500, stored: .notRead, tail: tail)
        #expect(Fix.breaks(hour) == [[600, 1800]])
        #expect(Fix.lines(hour, .lastHour, now: Fix.at(3500)).map(\.first) == [-95, 1800])
        #expect(Fix.words(hour, now: 3500).spoken == "No readings from 10:10\u{202F}AM to 10:30\u{202F}AM.")
        let stored = Fix.storeOver(.last24Hours, now: 3500, tails: [tail], knownUntil: -100, through: 3420)
        let day = Fix.history(.last24Hours, now: 3500, stored: stored, tail: tail)
        #expect(Fix.breaks(day) == [[660, 1800]])
    }

    // MARK: C3: the caption says what is shown

    /// R4: launched ten minutes ago and the store's read failed: the caption says since when Sight has read, at every
    /// range, and "the last hour" only when the sampler holds it.
    @Test(arguments: ChartRange.allCases)
    func `missing history says since when the chart's readings run (R4)`(range: ChartRange) {
        let tail = Fix.tail(Fix.readings(from: 0, to: 599, 0.5))
        let history = Fix.history(range, now: 600, stored: .readFailed, tail: tail)
        #expect(history.note.missingHistory == MissingHistory(reason: .notRead, shown: .since(Fix.at(0))))
        #expect(Fix.words(history, now: 600).caption
            == "Sight couldn't read its history, so this chart shows only what it has read since 10:00\u{202F}AM.")
    }

    @Test func `missing history says the last hour only when the sampler holds it, and when nothing is read`() {
        let hour = Fix.tail(Fix.readings(from: -3000, to: 599, 0.5))
        let full = Fix.history(.last24Hours, now: 600, stored: .readFailed, tail: hour)
        #expect(full.note.missingHistory == MissingHistory(reason: .notRead, shown: .lastHour))
        let nothing = Fix.history(.last7Days, now: 600, stored: .unavailable, tail: .empty)
        #expect(nothing.note.missingHistory == MissingHistory(reason: .notOpen, shown: .nothing))
        let covered = Fix.history(.lastHour, now: 600, stored: .unavailable, tail: hour)
        #expect(covered.note.missingHistory == nil, "the hour needed no store")
    }

    // MARK: C4: the hour is stitched line by line

    /// R3: one line's sampler reaches the window's start, another's does not, so the store is read for the chart. The
    /// line that is covered takes nothing from the store and gets no forced break.
    @Test func `a line the sampler covers is not stitched because another was (R3)`() {
        let whole = Fix.tail(Fix.readings(from: 0.7, to: 3599.7, 0.5))
        let young = Fix.tail(Fix.readings(from: 3000, to: 3599, 0.5))
        #expect(HistorySeries.request(for: .lastHour, now: Fix.at(3600.4), tails: [whole, young]) != nil)
        let stored = Fix.storeOver(.lastHour, now: 3600.4, tails: [whole, young], knownUntil: 3540, through: 3540)
        let history = Fix.history(.lastHour, now: 3600.4, stored: stored, tail: whole)
        #expect(history.series == whole.series)
        #expect(Fix.breaks(history).isEmpty)
    }

    // MARK: C5: break words are true

    /// R6: a break ended by a reading less than a second before now reads "from … to …".
    @Test func `a break a reading just ended reads from and to (R6)`() {
        let tail = Fix.tail(Fix.readings(from: 0, to: 59, 0.5) + [Fix.point(120.25, 0.5)], gaps: [Fix.gap(60, 121)])
        let stored = Fix.storeOver(.last24Hours, now: 120.75, tails: [tail], knownUntil: 0, through: 0)
        let history = Fix.history(.last24Hours, now: 120.75, stored: stored, tail: tail)
        #expect(Fix.breaks(history).last == [60, 120.25])
        #expect(history.note.endsInBreak == false)
        #expect(Fix.words(history, now: 120.75).spoken == "No readings from 10:01\u{202F}AM to 10:02\u{202F}AM.")
    }

    /// R7: the source stopped giving values at 10:40 and nothing known came since: "since …", at the hour and the day.
    @Test func `a break with nothing known after it reads since (R7)`() {
        let readings = Fix.readings(from: -600, to: 2400, 0.5) + (2401 ... 2460).map { Fix.unknownPoint(Double($0)) }
        let tail = Fix.tail(readings)
        let hour = Fix.history(.lastHour, now: 3000, stored: .notRead, tail: tail)
        #expect(hour.note.endsInBreak)
        #expect(Fix.breaks(hour).last == [2401, 3000])
        #expect(Fix.words(hour, now: 3000).spoken == "No readings since 10:40\u{202F}AM.")
        let stored = Fix.storeOver(.last24Hours, now: 3000, tails: [tail], knownUntil: -600, through: 2940)
        let day = Fix.history(.last24Hours, now: 3000, stored: stored, tail: tail)
        #expect(day.note.endsInBreak)
        #expect(Fix.words(day, now: 3000).spoken == "No readings since 10:41\u{202F}AM.")
    }

    // MARK: C6: a value that cannot be right is never drawn and never averaged in

    @Test(arguments: [1.5, -0.2, Double.nan, Double.infinity])
    func `a value that cannot be right breaks the hour, with words`(bad: Double) {
        let tail = Fix.tail(Fix.readings(from: 0, to: 59, 0.5) + [Fix.point(60, bad)] + Fix.readings(
            from: 61,
            to: 139,
            0.5
        ))
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history) == [[60, 61]])
        #expect(Fix.words(history, now: 140).spoken == "No readings for 1 second at 10:01\u{202F}AM.")
        #expect(Fix.lines(history, .lastHour, now: Fix.at(140)).map(\.first) == [0, 61])
    }

    @Test func `a value that cannot be right is left out of a minute's mean, and alone it is unknown`() {
        let first = Fix.readings(from: 0, to: 59, 0.5).map { $0.time == Fix.at(30) ? Fix.point(30, -0.2) : $0 }
        let tail = Fix.tail(first + Fix.readings(from: 60, to: 119, 1.5) + Fix.readings(from: 120, to: 139, 0.5))
        let history = Fix.history(.last24Hours, now: 140, stored: .unavailable, tail: tail)
        #expect(Fix.points(history) == [Point(30, 0.5), Point(90, nil), Point(139, 0.5)])
        #expect(Fix.breaks(history) == [[60, 120]])
    }

    @Test func `a stored bucket holding a value that cannot be right is unknown`() {
        let bad = HistoryBucket.Content.summary(BucketSummary(
            average: 0.9,
            minimum: 0.5,
            maximum: 1.5,
            last: 1,
            coverage: 1
        ))
        let stored = Fix.stored(.minute, Fix.buckets(from: -180, .minute, [Fix.summary(0.3), bad, Fix.summary(0.4)]))
        let history = Fix.history(.last24Hours, now: 140, stored: stored, tail: .empty)
        #expect(Array(Fix.points(history).prefix(3)) == [Point(-150, 0.3), Point(-90, nil), Point(-30, 0.4)])
        #expect(Fix.breaks(history).first == [-120, -60])
    }

    @Test func `a newest reading that cannot be right is not held, and the break goes on`() {
        let tail = Fix.tail(Fix.readings(from: 0, to: 138, 0.5) + [Fix.point(139, 1.5)])
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.lines(history, .lastHour, now: Fix.at(140)).last?.last == 138)
        #expect(history.note.endsInBreak)
        #expect(Fix.words(history, now: 140).spoken == "No readings since 10:02\u{202F}AM.")
    }

    // MARK: C7: the tail's rule is required

    /// R5: a source read once a minute, reads either side of minutes' edges, watched at one second now. Judged by its
    /// rule's slowest interval there is no break; judged by the interval in force there would be one every other
    /// minute. `HistoryTail` has no initializer that leaves the rule out.
    @Test func `a once-a-minute source watched now is judged by its rule (R5)`() {
        let straddling = (0 ..< 50).map { Fix.point(Double($0) * 60 + ($0 % 2 == 1 ? 0.05 : -0.05), 0.5) }
        let series = VitalSeries(readInterval: 1, points: straddling + Fix.readings(from: 3001, to: 3499, 0.5))
        let rule = SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(60))
        let tail = HistoryTail(series: series, rule: rule)
        #expect(tail.slowestInterval == 60)
        let stored = Fix.storeOver(.last24Hours, now: 3500, tails: [tail], knownUntil: -60, through: 3420)
        #expect(Fix.breaks(Fix.history(.last24Hours, now: 3500, stored: stored, tail: tail)).isEmpty)
        let byInterval = HistoryTail(series: series, slowestInterval: 1)
        #expect(!Fix.breaks(Fix.history(.last24Hours, now: 3500, stored: stored, tail: byInterval)).isEmpty)
    }

    // MARK: C8: missing and duplicate buckets

    /// R9: a provider that gives buckets for only part of the range. Where it gave none, the line breaks.
    @Test func `a stretch with no bucket breaks the line (R9)`() {
        let tail = Fix.tail(Fix.readings(from: -3600, to: -1, 0.5))
        let buckets = (0 ..< 400).map { HistoryBucket(
            start: Fix.at(-604_800 + Double($0) * 900),
            content: Fix.summary(0.3)
        ) }
        let history = Fix.history(
            .last7Days,
            now: 0,
            stored: Fix.stored(.quarterHour, buckets, through: -60),
            tail: tail
        )
        #expect(Fix.breaks(history) == [[-244_800, -3600]])
        #expect(Fix.lines(history, .last7Days, now: Fix.at(0)).count == 2)
    }

    /// R10: two buckets with the same start. Equal ones are one bucket; ones that disagree make that bucket unknown,
    /// since the chart cannot tell which is right. The order they come in changes nothing.
    @Test func `duplicate buckets give one answer whatever their order (R10)`() {
        let buckets = [
            HistoryBucket(start: Fix.at(-180), content: Fix.summary(0.3)),
            HistoryBucket(start: Fix.at(-120), content: Fix.unknown),
            HistoryBucket(start: Fix.at(-120), content: Fix.summary(0.9)),
            HistoryBucket(start: Fix.at(-60), content: Fix.summary(0.4)),
        ]
        let made = [buckets, buckets.reversed()].map {
            Fix.history(.last24Hours, now: 0, stored: Fix.stored(.minute, $0, through: 0), tail: .empty)
        }
        #expect(made[0] == made[1])
        #expect(Fix.points(made[0]) == [Point(-150, 0.3), Point(-90, nil), Point(-30, 0.4)])
        let same = [buckets[0], buckets[2], buckets[2], buckets[3]]
        let one = Fix.history(.last24Hours, now: 0, stored: Fix.stored(.minute, same, through: 0), tail: .empty)
        #expect(Fix.points(one) == [Point(-150, 0.3), Point(-90, 0.9), Point(-30, 0.4)])
    }

    // MARK: C10: the left edge depends only on the window

    /// Whether the window's first stretch reads as where the record begins or as a break does not depend on the
    /// bucket before the window, which is drawn only so a line can cross the left edge.
    @Test func `the left edge does not depend on the bucket before the window`() {
        let outside = [Fix.summary(0.3), Fix.unknown]
        let notes = outside.map { first in
            // From the bucket before the window to the one that holds now: 1,442 minutes.
            let contents = [first, Fix.unknown] + Array(repeating: Fix.summary(0.3), count: 1440)
            let buckets = Fix.buckets(from: -86340, .minute, contents)
            return Fix.history(.last24Hours, now: 140, stored: Fix.stored(.minute, buckets), tail: .empty).note
        }
        #expect(notes[0] == notes[1])
        #expect(notes[0].recordedSince == Fix.at(-86220))
        #expect(notes[0].breaks.isEmpty)
    }
}
