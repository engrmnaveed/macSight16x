// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// One test for each change the review made to the history code that no test caught (its surviving mutations M01,
/// M07, M08, M18, M21, M24, M26, M27, M28, U05, N13 and N37; M30 changed nothing). Each names the rule it holds.
/// U05, a break read as going on within five seconds, is held by `ChartNoteTests` and R6 in `HistoryReviewTests`.
@Suite(.hangCeiling)
struct HistoryRuleTests {
    typealias Fix = History
    typealias Point = History.Point

    /// M01: at 1 h after a launch, the store's minute that holds the sampler's first reading is not drawn: the
    /// sampler's readings cover it from there.
    @Test func `the store's minute under the sampler's first reading is not drawn`() {
        let contents = Array(repeating: Fix.summary(0.3), count: 10) + [Fix.summary(0.9)]
        let stored = Fix.stored(.minute, Fix.buckets(from: -600, .minute, contents), through: 60)
        let history = Fix.history(
            .lastHour,
            now: 140,
            stored: stored,
            tail: Fix.tail(Fix.readings(from: 30.5, to: 139.5, 0.5))
        )
        #expect(!Fix.points(history).contains { $0.value == 0.9 })
    }

    /// M07: a gap that starts exactly at a reading was ended by that reading, and breaks nothing.
    @Test func `a gap starting at a reading is ended by it`() {
        let tail = Fix.tail(
            Fix.readings(from: 0, to: 10, 0.5) + Fix.readings(from: 20, to: 139, 0.5),
            gaps: [Fix.gap(10, 20)],
            slowest: 60
        )
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history).isEmpty)
        #expect(Fix.lines(history, .lastHour, now: Fix.at(140)).count == 1)
    }

    /// M08: a gap that starts at the newest reading was ended by it: no break goes on after it.
    @Test func `a gap ended by the newest reading is not a break that goes on`() {
        let tail = Fix.tail(Fix.readings(from: 0, to: 150, 0.5), gaps: [Fix.gap(150, 300)], slowest: 60)
        let history = Fix.history(.lastHour, now: 151, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history).isEmpty)
        #expect(history.note.endsInBreak == false)
    }

    /// M18: two reads exactly twice the slowest interval apart did not follow one another: the minute between them is
    /// unknown (store.md §5: less than twice).
    @Test func `reads exactly twice the slowest interval apart have a break between them`() {
        let tail = Fix.tail(
            [Fix.point(-121, 0.5), Fix.point(-1, 0.5), Fix.point(131, 0.5)],
            interval: 60,
            slowest: 60
        )
        let history = Fix.history(.last24Hours, now: 140, stored: Fix.stored(.minute, []), tail: tail)
        #expect(Fix.points(history).contains(Point(-90, nil)))
        #expect(Fix.breaks(history).first == [-120, -1])
    }

    /// M21: a quarter hour with no known minute is unknown when any minute is, even if others had no read due. The
    /// first quarter hour, read from 9:55, is drawn at that reading, not before it (ruling E3).
    @Test func `a quarter hour with an unknown minute and no known one is unknown`() {
        let tail = Fix.tail(
            [Fix.point(-300, 0.5), Fix.unknownPoint(10), Fix.unknownPoint(200), Fix.point(960, 0.5)],
            interval: 300,
            slowest: 300
        )
        let history = Fix.history(.last7Days, now: 1000, stored: .unavailable, tail: tail)
        #expect(Fix.points(history) == [Point(-300, 0.5), Point(450, nil), Point(960, 0.5)])
        #expect(Fix.breaks(history) == [[0, 960]])
    }

    /// M24: a quarter hour's value is the mean of its minutes' means, as the store's is, not of its readings, and not
    /// one minute's. The newest reading, 0.8, follows it as a point of its own (ruling E2).
    @Test func `a quarter hour is the mean of its minutes' means`() throws {
        let tail = Fix.tail(Fix.readings(from: 0, to: 59, 0.2) + [Fix.point(60, 0.8)])
        let history = Fix.history(.last7Days, now: 61, stored: .unavailable, tail: tail)
        #expect(Fix.points(history).last == Point(60, 0.8))
        let point = try #require(Fix.points(history).first { $0.seconds == 60 })
        #expect(point.seconds == 60)
        #expect(abs((point.value ?? 0) - 0.5) < 1e-12)
    }

    /// M26: whether reads followed one another is judged by the rule's slowest interval, not the one in force now.
    @Test func `the quiet rule is judged by the slowest interval, not the one in force`() {
        let tail = HistoryTail(
            series: VitalSeries(
                readInterval: 1,
                points: [Fix.point(-61, 0.5), Fix.point(30, 0.5), Fix.point(139, 0.5)]
            ),
            slowestInterval: 60
        )
        let history = Fix.history(.last24Hours, now: 140, stored: Fix.stored(.minute, []), tail: tail)
        #expect(Fix.breaks(history).isEmpty)
    }

    /// M27: a rule's slowest interval is the one while nobody watches, or while watched for a source not read
    /// otherwise.
    @Test func `a rule's slowest interval is its interval while nobody watches`() {
        let watchedOnly = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        let both = SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(60))
        #expect(HistoryTail(series: .empty, rule: both).slowestInterval == 60)
        #expect(HistoryTail(series: .empty, rule: watchedOnly).slowestInterval == 5)
    }

    /// M28: a bucket in which no read was due does not end a break: the break ends at the next thing known.
    @Test func `no read due does not end a break`() {
        let contents = [Fix.summary(0.3), Fix.unknown, .noReadDue, Fix.summary(0.4), Fix.summary(0.4), Fix.summary(0.4)]
        let stored = Fix.stored(.minute, Fix.buckets(from: -240, .minute, contents))
        let history = Fix.history(.last24Hours, now: 140, stored: stored, tail: .empty)
        #expect(Fix.breaks(history).first == [-180, -60])
    }

    /// Found by the property test's check that no break covers a reading: a reading that gave nothing, one known
    /// reading, then nothing read for a while are two breaks with the reading between them, never one break over it.
    @Test func `a lone reading between two breaks keeps them apart`() {
        let tail = Fix.tail(
            Fix.readings(from: 0, to: 9, 0.5) + [Fix.unknownPoint(10), Fix.point(11, 0.5)]
                + Fix.readings(from: 100, to: 139, 0.5)
        )
        let history = Fix.history(.lastHour, now: 140, stored: .notRead, tail: tail)
        #expect(Fix.breaks(history) == [[10, 11], [11, 100]])
    }

    /// N13: the tail is put into buckets from one bucket before the window at the earliest; older readings are not
    /// drawn.
    @Test func `the tail is not drawn before the window`() {
        let tail = Fix.tail(Fix.readings(from: -108_000, to: 139, every: 60, 0.5), interval: 60, slowest: 60)
        let history = Fix.history(.last24Hours, now: 140, stored: .unavailable, tail: tail)
        let earliest = Fix.at(140).addingTimeInterval(-86400 - 60)
        #expect(history.series.points
            .allSatisfy { $0.time >= HistoryResolution.minute.bucketStart(containing: earliest) })
    }

    /// M1-31: while the store has not answered, the chart draws the sampler's readings with their breaks, and says
    /// neither that history is missing nor that the record begins with them, at every range; nobody knows it yet.
    @Test(arguments: ChartRange.allCases)
    func `while the store has not answered nothing is said of what lies before the readings`(range: ChartRange) {
        let tail = Fix.tail(Fix.readings(from: 0, to: 299, 0.5) + Fix.readings(from: 480, to: 599, 0.5))
        let waiting = Fix.history(range, now: 600, stored: .notAnswered, tail: tail)
        let answered = Fix.history(range, now: 600, stored: .readFailed, tail: tail)
        #expect(waiting.series == answered.series)
        #expect(waiting.note.breaks == answered.note.breaks)
        #expect(waiting.note.hasBreaks == (range == .lastHour || range == .last24Hours))
        #expect(waiting.note.missingHistory == nil)
        #expect(waiting.note.recordedSince == nil)
        #expect(Fix.words(waiting, now: 600).caption == nil)
    }

    /// N37: a gap is part of the sampler's record: a tail that begins with a gap at the window's start reaches it, so
    /// the hour needs no store and says nothing is missing.
    @Test func `a tail that begins with a gap reaches the window's start`() {
        let tail = Fix.tail(Fix.readings(from: -3400, to: 139, 0.5), gaps: [Fix.gap(-3470, -3400)])
        #expect(HistorySeries.request(for: .lastHour, now: Fix.now, tails: [tail]) == nil)
        let history = Fix.history(.lastHour, now: 140, stored: .unavailable, tail: tail)
        #expect(history.note.missingHistory == nil)
    }
}
