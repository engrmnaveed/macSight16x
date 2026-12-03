// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// Fixed settings for formatter tests, so results are the same on every machine.
enum Fixture {
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!
    static let london = TimeZone(identifier: "Europe/London")!
    static let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    /// US English, Gregorian calendar, Pacific time: the base the copy guide is written for.
    static let usEnglish = formatter()

    /// The narrow no-break space Foundation puts between a time and "AM" or "PM" in US English.
    static let beforeMeridiem = "\u{202F}"

    /// "Now" in the copy guide's sample data: Wednesday, 10:02. Here 2 December 2026, Pacific time.
    static let now = date(2026, 12, 2, 10, 2)

    static func formatter(_ locale: String = "en_US", timeZone: TimeZone = pacific) -> SightFormatter {
        SightFormatter(
            locale: Locale(identifier: locale),
            calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )
    }

    static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0,
        in timeZone: TimeZone = pacific
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: components)!
    }
}

struct SightFormatterTests {
    @Test func `placeholder is an em dash`() {
        #expect(SightFormatter.placeholder == "\u{2014}")
    }

    @Test func `keeps the settings it was given`() {
        let formatter = Fixture.formatter("en_GB", timeZone: Fixture.tokyo)
        #expect(formatter.locale.identifier == "en_GB")
        #expect(formatter.timeZone == Fixture.tokyo)
        #expect(formatter.calendar.identifier == .gregorian)
        #expect(formatter.calendar.timeZone == Fixture.tokyo)
    }
}
