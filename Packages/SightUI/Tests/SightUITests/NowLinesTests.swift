// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// Which of Activity's lines the Now page shows, and under which heading (docs/engineering/views.md §16.4): the newest
/// five of today that are newer than the last look, or else the newest five of today.
struct NowLinesTests {
    private static let now = ActivitySamples.now
    private static let calendar = FixedRendering.formatter.calendar

    /// A line `minutes` before now, with that number as its identity.
    private static func line(_ minutes: Int) -> ActivityLine {
        ActivitySamples.line(UInt64(minutes + 10000), .agent, minutesAgo: Double(minutes), [.name("Claude Code")])
    }

    private static func gap(from: Double, to: Double) -> ActivityGapLine {
        ActivityGapLine(
            from: now.addingTimeInterval(-from * 60),
            to: now.addingTimeInterval(-to * 60),
            reason: .known(.notRunning),
            now: now,
            formatter: FixedRendering.formatter
        )
    }

    private static func lines(
        _ minutes: [Int],
        gaps: [ActivityGapLine] = [],
        lastLook: Double? = nil
    ) -> NowLines? {
        NowLines(
            ActivityTimeline(lines: minutes.map(line), now: now, depth: .glance, gaps: gaps),
            lastLook: lastLook.map { now.addingTimeInterval(-$0 * 60) },
            calendar: calendar
        )
    }

    /// How many minutes ago each entry is, which is how the lines above are told apart.
    private static func shown(_ lines: NowLines?) -> [Double]? {
        lines?.entries.map { now.timeIntervalSince($0.time) / 60 }
    }

    // MARK: Since the last look

    @Test func `what is newer than the last look stands under its heading`() {
        let lines = Self.lines([1, 4, 22, 31], lastLook: 19)
        #expect(lines?.heading == .sinceYouLooked)
        #expect(Self.shown(lines) == [1, 4])
        #expect(lines?.now == Self.now)
    }

    /// What happened at the very moment of the look was on the page then.
    @Test func `a line of the moment of the look is not newer than it`() {
        #expect(Self.shown(Self.lines([1, 4, 22], lastLook: 4)) == [1])
    }

    @Test func `at most five are shown, the newest`() {
        #expect(NowLines.maximumLines == 5)
        #expect(Self.shown(Self.lines([1, 2, 3, 4, 5, 6, 7], lastLook: 60)) == [1, 2, 3, 4, 5])
        #expect(Self.shown(Self.lines([1, 2, 3, 4, 5, 6, 7])) == [1, 2, 3, 4, 5])
    }

    // MARK: Earlier today

    @Test func `with no last look, the newest of today stand under Earlier today`() {
        let lines = Self.lines([1, 4, 22])
        #expect(lines?.heading == .earlierToday)
        #expect(Self.shown(lines) == [1, 4, 22])
    }

    /// Also where the clock was set back, so that the look is ahead of now.
    @Test(arguments: [0.5, -90])
    func `with nothing newer than the last look, the newest of today stand under Earlier today`(look: Double) {
        let lines = Self.lines([1, 4, 22], lastLook: look)
        #expect(lines?.heading == .earlierToday)
        #expect(Self.shown(lines) == [1, 4, 22])
    }

    // MARK: Today alone

    /// It is 10:02: a line shows a clock time alone, so one of yesterday would read as today's.
    @Test func `nothing of an earlier day is shown, whenever the last look was`() {
        #expect(Self.shown(Self.lines([1, 601, 603, 700])) == [1, 601])
        #expect(Self.shown(Self.lines([1, 601, 603, 700], lastLook: 900)) == [1, 601])
        #expect(Self.lines([603, 700]) == nil)
        #expect(Self.lines([603, 700], lastLook: 900) == nil)
        #expect(Self.lines([]) == nil)
    }

    /// The midnight is the formatter's, not the Mac's.
    @Test func `today is the day of the calendar given`() throws {
        var calendar = Self.calendar
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: -9 * 3600))
        let timeline = ActivityTimeline(lines: [Self.line(1), Self.line(90)], now: Self.now, depth: .glance)
        #expect(Self.shown(NowLines(timeline, lastLook: nil, calendar: calendar)) == [1])
    }

    /// As in Activity, where it is today's and just now.
    @Test func `a line dated a little ahead of now is shown`() {
        #expect(Self.shown(Self.lines([-1, 4])) == [-1, 4])
    }

    // MARK: Shown later

    /// The page words a day again that got too old. Its lines are the ones that stood there, under their heading.
    @Test func `the same lines can be shown at a later moment`() throws {
        let lines = try #require(Self.lines([1, 4, 22], lastLook: 19))
        let later = Self.now.addingTimeInterval(180)
        let shown = try #require(lines.asOf(later, calendar: Self.calendar))
        #expect(shown.entries == lines.entries && shown.heading == .sinceYouLooked && shown.now == later)
        #expect(lines.asOf(lines.now, calendar: Self.calendar) == lines)
    }

    /// Past midnight a line of the day before would read as one of today.
    @Test func `what is of the day before by then is left out`() throws {
        let lines = try #require(Self.lines([1, 4, 22]))
        let midnight = Self.calendar.startOfDay(for: Self.now.addingTimeInterval(86400))
        #expect(lines.asOf(midnight.addingTimeInterval(-1), calendar: Self.calendar)?.entries == lines.entries)
        #expect(lines.asOf(midnight, calendar: Self.calendar) == nil)
        let across = try #require(Self.lines([-900, 1]))
        #expect(across.asOf(midnight, calendar: Self.calendar)?.entries.count == 1)
    }

    // MARK: Gaps

    /// Without it the lines would be silent there, which reads as "nothing happened".
    @Test func `a stretch that Sight could not see takes its place among the lines`() {
        let gaps = [Self.gap(from: 40, to: 10), Self.gap(from: 800, to: 700)]
        let lines = Self.lines([1, 4, 45], gaps: gaps)
        #expect(Self.shown(lines) == [1, 4, 10, 45])
        #expect(lines?.entries.map(\.isLine) == [true, true, false, true])
        #expect(Self.shown(Self.lines([1, 4, 45], gaps: gaps, lastLook: 5)) == [1, 4])
        #expect(Self.shown(Self.lines([1, 2, 3, 4, 45], gaps: gaps)) == [1, 2, 3, 4, 10])
    }

    @Test func `a stretch that Sight could not see is shown alone too`() {
        let lines = Self.lines([], gaps: [Self.gap(from: 40, to: 10)], lastLook: 20)
        #expect(lines?.heading == .sinceYouLooked && Self.shown(lines) == [10])
    }

    // MARK: Printing

    @Test func `printing the lines shows no sentence`() {
        let lines = Self.lines([1, 4])
        var dumped = ""
        dump(lines, to: &dumped)
        for text in [String(describing: lines), String(reflecting: lines), dumped] {
            #expect(!text.contains("Claude"), "\(text)")
        }
    }
}
