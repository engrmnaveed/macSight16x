// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a gap's line says where why Sight could not see is not known, and what tells one line from another (views.md
/// §13.8). The words of the reasons that are known are `ActivityStateTests`'s.
struct ActivityGapLineTests {
    static let formatter = FixedRendering.formatter
    static let now = ActivitySamples.now

    /// Every reason a gap can be given with, known or not.
    static let reasons = GapReason.allCases.map(Observed.known) + UnknownReason.allCases.map(Observed.unknown)

    /// The sample day's 3:25 to 7:41 for a line with this reason, or other times, in minutes before now.
    static func line(
        _ reason: Observed<GapReason>,
        from: Double = 397,
        to: Double = 141
    ) -> ActivityGapLine {
        ActivityGapLine(
            from: now.addingTimeInterval(-from * 60), to: now.addingTimeInterval(-to * 60), reason: reason,
            now: now, formatter: formatter
        )
    }

    @Test(arguments: UnknownReason.allCases)
    func `a gap whose reason is not known says that Sight wasn't looking, and no reason`(_ why: UnknownReason) {
        #expect(Self.line(.unknown(why)).text == "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.")
    }

    /// "Wasn't running" is a reason like any other: it is said where it is known, and nowhere else.
    @Test(arguments: reasons)
    func `only a gap known to be one in which Sight wasn't running says so`(_ reason: Observed<GapReason>) {
        let text = Self.line(reason).text
        #expect(text.contains("running") == (reason == .known(.notRunning)), "\(text)")
        #expect(text.contains("looking") == (!reason.isKnown || reason == .known(.notLooking)), "\(text)")
    }

    @Test func `one with no known reason that began on an earlier day says the day`() {
        #expect(Self.line(.unknown(.notReported), from: 16 * 60, to: 60).text
            == "Sight wasn't looking from yesterday at 6:02\u{202F}PM to 9:02\u{202F}AM.")
    }

    /// Its two times are one time of the clock, and the day tells them apart, so it says both and no length.
    @Test func `one of exactly a day says its two times`() {
        #expect(Self.line(.known(.notRunning), from: 62 + 24 * 60, to: 62).text
            == "Sight wasn't running from yesterday at 9:00\u{202F}AM to 9:00\u{202F}AM.")
    }

    // MARK: Two times that read the same

    /// A line made of a gap that began so many seconds after a minute of the sample day and lasted so long.
    private static func line(
        after seconds: Double, lasting length: Double, _ reason: Observed<GapReason> = .unknown(.notReported)
    ) -> ActivityGapLine {
        let from = now.addingTimeInterval(-3600 + seconds)
        return ActivityGapLine(
            from: from, to: from.addingTimeInterval(length), reason: reason, now: now, formatter: formatter
        )
    }

    @Test func `a gap within a minute says how long it was, and when`() {
        #expect(Self.reasons.map { Self.line(after: 5, lasting: 35, $0).text } == [
            "Sight wasn't running for 35 seconds at 9:02\u{202F}AM.",
            "Network visibility was off for 35 seconds at 9:02\u{202F}AM.",
            "Sight may have missed connections for 35 seconds at 9:02\u{202F}AM.",
            "Sight may have missed connections for 35 seconds at 9:02\u{202F}AM.",
            "Sight may have missed connections for 35 seconds at 9:02\u{202F}AM.",
            "Sight wasn't looking for 35 seconds at 9:02\u{202F}AM.",
            "Sight may have missed connections for 35 seconds at 9:02\u{202F}AM.",
            "Sight may have missed connections for 35 seconds at 9:02\u{202F}AM.",
        ] + UnknownReason.allCases.map { _ in "Sight wasn't looking for 35 seconds at 9:02\u{202F}AM." })
        let line = Self.line(after: 5, lasting: 35)
        #expect(ActivitySpoken.gap(line, now: Self.now, formatter: Self.formatter).label == line.text)
        #expect(ActivitySpoken.tableGap(line, now: Self.now, formatter: Self.formatter).label == line.text)
    }

    /// To the nearest second, and never none: at 4× a gap of any length has a row.
    @Test(arguments: [(0.0, "1 second"), (0.4, "1 second"), (1.4, "1 second"), (15.5, "16 seconds"), (59.8, "1 min")])
    func `the length is of whole seconds`(length: Double, words: String) {
        #expect(Self.line(after: 0, lasting: length).text == "Sight wasn't looking for \(words) at 9:02\u{202F}AM.")
    }

    /// Over the turn of a minute the two times say when, however short it was. However it fell, no line says from one
    /// time to the same one, the hour a clock shows twice included.
    @Test func `no line has two times that read the same`() throws {
        #expect(Self.line(after: 50, lasting: 20).text == "Sight wasn't looking from 9:02\u{202F}AM to 9:03\u{202F}AM.")
        for seconds in stride(from: 0.0, to: 120, by: 7) {
            for length in stride(from: 0.0, to: 180, by: 11) {
                let words = Self.line(after: seconds, lasting: length).text.split(separator: " from ")
                guard words.count == 2 else { continue }
                let times = words[1].dropLast().split(separator: " to ")
                #expect(times.count == 2 && times[0] != times[1], "\(words)")
            }
        }
        let york = try SightFormatter(
            locale: Self.formatter.locale, calendar: Self.formatter.calendar,
            timeZone: #require(TimeZone(identifier: "America/New_York"))
        )
        let first = try Date("2026-11-01T05:12:00Z", strategy: .iso8601)
        let line = ActivityGapLine(
            from: first, to: first.addingTimeInterval(3600), reason: .known(.notRunning),
            now: first.addingTimeInterval(7200), formatter: york
        )
        #expect(line.text == "Sight wasn't running for 1 h at 1:12\u{202F}AM.")
    }

    @Test func `it is read aloud as it is drawn, in the timeline and in the table`() {
        let line = Self.line(.unknown(.notReported))
        let spoken = SpokenElement(
            label: "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.", value: "7:41\u{202F}AM"
        )
        #expect(ActivitySpoken.gap(line, now: Self.now, formatter: Self.formatter) == spoken)
        #expect(ActivitySpoken.tableGap(line, now: Self.now, formatter: Self.formatter) == spoken)
    }

    @Test func `a line is told from another by its gap's two times and its reason`() {
        let lines = Self.reasons.map { Self.line($0) }
            + [Self.line(.known(.notRunning), from: 398), Self.line(.known(.notRunning), to: 140)]
        #expect(Set(lines.map(\.id)).count == lines.count)
        #expect(Self.line(.unknown(.notReported)).id == Self.line(.unknown(.notReported)).id)
        #expect(lines.allSatisfy { $0.time == $0.to })
    }
}
