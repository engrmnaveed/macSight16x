// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The one range control's ranges (PRD VIT-8): a window that ends now and is exactly as long as the range, whatever the
/// clock does inside it; the words shown and read; and the five time labels under a chart, across a day, a month, a
/// year and both clock changes.
struct ChartRangeTests {
    private static let utc = VitalsFixture.formatter
    private static let newYork = SightFormatter(
        locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "America/New_York") ?? .gmt
    )

    /// A time in UTC from its parts.
    private static func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    // MARK: Windows

    @Test(arguments: ChartRange.allCases)
    func `a range's window ends now and is exactly as long as the range`(range: ChartRange) {
        // 12:00 on 8 March 2026 in New York, the day the clocks went forward: the window is counted in seconds, so 24
        // hours before is 11:00 on the clock the day before.
        let now = Self.utcDate(2026, 3, 8, 16)
        let window = range.window(endingAt: now)
        #expect(window.end == now)
        #expect(window.duration == range.duration)
    }

    @Test func `the ranges are an hour, a day, a week and thirty days`() {
        #expect(ChartRange.allCases.map(\.duration) == [3600, 86400, 604_800, 2_592_000])
    }

    @Test func `a range survives coding unchanged`() throws {
        for range in ChartRange.allCases {
            let decoded = try JSONDecoder().decode(ChartRange.self, from: JSONEncoder().encode(range))
            #expect(decoded == range)
        }
    }

    // MARK: Words

    @Test func `each range is shown and read in the plan's words`() {
        #expect(ChartRange.allCases.map(\.title) == ["1 h", "24 h", "7 d", "30 d"])
        #expect(ChartRange.allCases.map(\.spoken) == ["1 hour", "24 hours", "7 days", "30 days"])
        #expect(ChartRange.allCases.map(\.chartTitle) == ["Last hour", "Last 24 hours", "Last 7 days", "Last 30 days"])
        #expect(ChartRange.allCases.map(\.chartSpoken) == ["last hour", "last 24 hours", "last 7 days", "last 30 days"])
    }

    // MARK: Time labels

    /// A range, the moment its window ends, the formatter's time zone, and the labels under the chart. US English puts
    /// a narrow no-break space (U+202F) before "AM" and "PM".
    struct Labels: Sendable, CustomTestStringConvertible {
        let range: ChartRange
        let now: Date
        let newYork: Bool
        let texts: [String]
        let note: String
        var testDescription: String {
            note
        }
    }

    @Test(arguments: [
        Labels(
            range: .lastHour, now: utcDate(2026, 12, 10, 0, 30), newYork: false,
            texts: ["11:30\u{202F}PM", "11:45\u{202F}PM", "12:00\u{202F}AM", "12:15\u{202F}AM", "now"],
            note: "an hour across midnight"
        ),
        Labels(
            range: .last24Hours, now: utcDate(2026, 12, 10, 0), newYork: false,
            texts: ["12:00\u{202F}AM", "6:00\u{202F}AM", "12:00\u{202F}PM", "6:00\u{202F}PM", "now"],
            note: "a day ending at midnight"
        ),
        Labels(
            range: .last24Hours, now: utcDate(2026, 3, 8, 16), newYork: true,
            texts: ["11:00\u{202F}AM", "5:00\u{202F}PM", "11:00\u{202F}PM", "6:00\u{202F}AM", "now"],
            note: "a day across the clocks going forward"
        ),
        Labels(
            range: .last24Hours, now: utcDate(2026, 11, 1, 17), newYork: true,
            texts: ["1:00\u{202F}PM", "7:00\u{202F}PM", "1:00\u{202F}AM", "6:00\u{202F}AM", "now"],
            note: "a day across the clocks going back"
        ),
        Labels(
            range: .last7Days, now: utcDate(2028, 3, 3, 10), newYork: false,
            texts: ["Feb 25", "Feb 27", "Feb 28", "Mar 1", "now"], note: "a week across the end of a leap February"
        ),
        Labels(
            range: .last7Days, now: utcDate(2026, 12, 10, 23), newYork: false,
            texts: ["Dec 3", "Dec 5", "Dec 7", "Yesterday", "now"], note: "a week with yesterday in it"
        ),
        Labels(
            range: .last30Days, now: utcDate(2027, 3, 1, 12), newYork: false,
            texts: ["Jan 30", "Feb 7", "Feb 14", "Feb 22", "now"], note: "thirty days across a short February"
        ),
        Labels(
            range: .last30Days, now: utcDate(2027, 1, 10, 12), newYork: false,
            texts: ["Dec 11, 2026", "Dec 19, 2026", "Dec 26, 2026", "Jan 3", "now"], note: "thirty days across a year"
        ),
    ])
    func `a chart's time labels`(labels: Labels) {
        let formatter = labels.newYork ? Self.newYork : Self.utc
        let made = labels.range.axisLabels(endingAt: labels.now, formatter: formatter)
        #expect(made.map(\.text) == labels.texts)
        #expect(made.map(\.position) == [0, 0.25, 0.5, 0.75, 1])
        let window = labels.range.window(endingAt: labels.now)
        #expect(made.map(\.time) == made.map { window.start.addingTimeInterval($0.position * window.duration) })
    }
}
