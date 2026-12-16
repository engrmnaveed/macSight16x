// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct SightFormatterTimeTests {
    private static let space = Fixture.beforeMeridiem

    /// Expected text in US English (12-hour clock, month first) and British English (24-hour, day first).
    struct Locales: Sendable {
        let usEnglish: String
        let britishEnglish: String

        init(_ usEnglish: String, _ britishEnglish: String) {
            self.usEnglish = usEnglish
            self.britishEnglish = britishEnglish
        }
    }

    /// Clock times from the copy guide. The guide writes them in 24-hour form ("09:40"), which is
    /// what a 24-hour locale gives. US English, the base, gives 12-hour form ("9:40 AM").
    @Test(arguments: [
        (Fixture.date(2026, 12, 2, 10, 2), Locales("10:02\(space)AM", "10:02")), // "now"
        (Fixture.date(2026, 12, 2, 9, 40), Locales("9:40\(space)AM", "09:40")), // the hold
        (Fixture.date(2026, 12, 2, 9, 58), Locales("9:58\(space)AM", "09:58")),
        (Fixture.date(2026, 12, 2, 10, 1), Locales("10:01\(space)AM", "10:01")),
        (Fixture.date(2026, 12, 2, 9, 2), Locales("9:02\(space)AM", "09:02")), // E1
        (Fixture.date(2026, 12, 2, 22, 0), Locales("10:00\(space)PM", "22:00")), // quiet hours start
        (Fixture.date(2026, 12, 2, 7, 0), Locales("7:00\(space)AM", "07:00")), // quiet hours end
        (Fixture.date(2026, 12, 2, 18, 0), Locales("6:00\(space)PM", "18:00")), // daily digest
        (Fixture.date(2026, 12, 2, 3, 10), Locales("3:10\(space)AM", "03:10")),
        (Fixture.date(2026, 12, 2, 0, 0), Locales("12:00\(space)AM", "00:00")),
        (Fixture.date(2026, 12, 2, 12, 0), Locales("12:00\(space)PM", "12:00")),
    ] as [(Date, Locales)])
    func `clock time in the system format`(date: Date, expected: Locales) {
        #expect(Fixture.usEnglish.clockTime(date) == expected.usEnglish)
        #expect(Fixture.formatter("en_GB").clockTime(date) == expected.britishEnglish)
    }

    /// The clock time with seconds (B4's "10:01:12"), in the same locale and hour-cycle handling
    /// as the clock time: 12-hour in US English, 24-hour in British English, midnight and noon.
    @Test(arguments: [
        (Fixture.date(2026, 12, 2, 10, 1, 12), Locales("10:01:12\(space)AM", "10:01:12")),
        (Fixture.date(2026, 12, 2, 9, 40, 7), Locales("9:40:07\(space)AM", "09:40:07")),
        (Fixture.date(2026, 12, 2, 0, 0, 0), Locales("12:00:00\(space)AM", "00:00:00")),
        (Fixture.date(2026, 12, 2, 12, 0, 59), Locales("12:00:59\(space)PM", "12:00:59")),
        (Fixture.date(2026, 12, 2, 23, 59, 59), Locales("11:59:59\(space)PM", "23:59:59")),
    ] as [(Date, Locales)])
    func `clock time with seconds in the system format`(date: Date, expected: Locales) {
        #expect(Fixture.usEnglish.clockTimeWithSeconds(date) == expected.usEnglish)
        #expect(Fixture.formatter("en_GB").clockTimeWithSeconds(date) == expected.britishEnglish)
    }

    @Test func `seconds follow a 24-hour preference, another language, and the time zone`() {
        let date = Fixture.date(2026, 12, 2, 9, 40, 7)
        #expect(Fixture.formatter("en_US@hours=h23").clockTimeWithSeconds(date) == "09:40:07")
        #expect(Fixture.formatter("de_DE").clockTimeWithSeconds(date) == "09:40:07")
        #expect(Fixture.formatter("ja_JP").clockTimeWithSeconds(date) == "9:40:07")
        #expect(Fixture.formatter("en_GB", timeZone: Fixture.tokyo).clockTimeWithSeconds(date) == "02:40:07")
        let placeholder = Fixture.formatter("en_US").clockTimeWithSeconds(Date(timeIntervalSince1970: .nan))
        #expect(placeholder == SightFormatter.placeholder)
    }

    @Test func `a 24-hour preference in a US locale gives 24-hour times`() {
        let date = Fixture.date(2026, 12, 2, 9, 40)
        #expect(Fixture.formatter("en_US@hours=h23").clockTime(date) == "09:40")
    }

    @Test func `clock time is read in the time zone given`() {
        let instant = Fixture.date(2026, 12, 2, 9, 40, in: Fixture.pacific)
        #expect(Fixture.formatter("en_GB", timeZone: Fixture.pacific).clockTime(instant) == "09:40")
        #expect(Fixture.formatter("en_GB", timeZone: Fixture.london).clockTime(instant) == "17:40")
        #expect(Fixture.formatter("en_GB", timeZone: Fixture.tokyo).clockTime(instant) == "02:40")
    }

    /// Relative for the last hour ("3 min ago"), clock time after. "Now" is 10:02.
    @Test(arguments: [
        (Fixture.now, "Just now"),
        (Fixture.now.addingTimeInterval(-0.999), "Just now"), // under a second ago
        (Fixture.date(2026, 12, 2, 10, 1, 59), "1 second ago"),
        (Fixture.date(2026, 12, 2, 10, 1, 48), "12 seconds ago"),
        (Fixture.date(2026, 12, 2, 10, 1, 1), "59 seconds ago"),
        (Fixture.date(2026, 12, 2, 10, 1), "1 min ago"), // "It stopped at 10:01, 1 min ago."
        (Fixture.date(2026, 12, 2, 9, 59), "3 min ago"),
        (Fixture.date(2026, 12, 2, 9, 40), "22 min ago"),
        (Fixture.date(2026, 12, 2, 9, 2, 1), "59 min ago"),
        (Fixture.date(2026, 12, 2, 9, 2), "9:02\(space)AM"),
        (Fixture.date(2026, 12, 2, 8, 47), "8:47\(space)AM"),
        (Fixture.date(2026, 12, 2, 3, 10), "3:10\(space)AM"),
        (Fixture.date(2026, 12, 1, 23, 59), "11:59\(space)PM"),
        (Fixture.now.addingTimeInterval(0.4), "Just now"), // slightly ahead: clock skew
        (Fixture.date(2026, 12, 2, 10, 2, 59), "Just now"),
        (Fixture.date(2026, 12, 2, 10, 3), "10:03\(space)AM"), // a minute or more ahead
        (Fixture.date(2026, 12, 2, 10, 5), "10:05\(space)AM"), // never "-3 min ago"
    ] as [(Date, String)])
    func `timestamps`(date: Date, expected: String) {
        #expect(Fixture.usEnglish.timestamp(date, now: Fixture.now) == expected)
    }

    @Test func `inside a sentence "just now" is lowercase`() {
        let formatter = Fixture.usEnglish
        #expect(formatter.timestamp(Fixture.now, now: Fixture.now, context: .middleOfSentence) == "just now")
        #expect(formatter.timestamp(Fixture.now, now: Fixture.now, context: .beginningOfSentence) == "Just now")
        let earlier = Fixture.date(2026, 12, 2, 9, 59)
        #expect(formatter.timestamp(earlier, now: Fixture.now, context: .middleOfSentence) == "3 min ago")
    }

    @Test(arguments: [
        (Fixture.date(2026, 12, 2, 9, 40), Locales("Today", "Today")),
        (Fixture.date(2026, 12, 2, 0, 0), Locales("Today", "Today")),
        (Fixture.date(2026, 12, 2, 23, 59), Locales("Today", "Today")),
        (Fixture.date(2026, 12, 1, 23, 59), Locales("Yesterday", "Yesterday")),
        (Fixture.date(2026, 12, 1, 0, 0), Locales("Yesterday", "Yesterday")),
        (Fixture.date(2026, 11, 30, 23, 59), Locales("Nov 30", "30 Nov")),
        (Fixture.date(2026, 12, 3, 9, 0), Locales("Dec 3", "3 Dec")),
        (Fixture.date(2026, 3, 12, 9, 0), Locales("Mar 12", "12 Mar")), // grants, §8
        (Fixture.date(2026, 4, 2, 9, 0), Locales("Apr 2", "2 Apr")),
        (Fixture.date(2026, 1, 3, 9, 0), Locales("Jan 3", "3 Jan")),
        (Fixture.date(2026, 2, 20, 9, 0), Locales("Feb 20", "20 Feb")),
        (Fixture.date(2026, 6, 9, 9, 0), Locales("Jun 9", "9 Jun")),
        (Fixture.date(2026, 8, 8, 9, 0), Locales("Aug 8", "8 Aug")),
        (Fixture.date(2025, 6, 9, 9, 0), Locales("Jun 9, 2025", "9 Jun 2025")),
        (Fixture.date(2027, 1, 3, 9, 0), Locales("Jan 3, 2027", "3 Jan 2027")),
    ] as [(Date, Locales)])
    func `days`(date: Date, expected: Locales) {
        #expect(Fixture.usEnglish.day(date, now: Fixture.now) == expected.usEnglish)
        #expect(Fixture.formatter("en_GB").day(date, now: Fixture.now) == expected.britishEnglish)
    }

    /// Inside a sentence the relative days are lowercase: "Last checked today at 09:02" (E1).
    @Test(arguments: [
        (Fixture.date(2026, 12, 2, 9, 2), "today"),
        (Fixture.date(2026, 12, 1, 9, 2), "yesterday"),
        (Fixture.date(2026, 3, 12, 9, 0), "Mar 12"),
        (Fixture.date(2025, 6, 9, 9, 0), "Jun 9, 2025"),
    ] as [(Date, String)])
    func `days inside a sentence`(date: Date, expected: String) {
        #expect(Fixture.usEnglish.day(date, now: Fixture.now, context: .middleOfSentence) == expected)
    }

    @Test(arguments: [.standalone, .beginningOfSentence, .listItem, .unknown] as [FormatStyleCapitalizationContext])
    func `days elsewhere are capitalized`(context: FormatStyleCapitalizationContext) {
        let today = Fixture.date(2026, 12, 2, 9, 2)
        let yesterday = Fixture.date(2026, 12, 1, 9, 2)
        #expect(Fixture.usEnglish.day(today, now: Fixture.now, context: context) == "Today")
        #expect(Fixture.usEnglish.day(yesterday, now: Fixture.now, context: context) == "Yesterday")
    }

    /// Dates that cannot be right: not finite, or outside the years 1970 to 2999 in UTC. The
    /// bounds are checked on the raw number, so the result does not depend on how the installed
    /// Foundation compares or formats such dates. Each date carries a name because a date that
    /// is not finite prints as empty text in the test log.
    @Test(arguments: [
        ("not a number", Date(timeIntervalSinceReferenceDate: .nan)),
        ("infinity", Date(timeIntervalSinceReferenceDate: .infinity)),
        ("minus infinity", Date(timeIntervalSinceReferenceDate: -.infinity)),
        ("a second before 1970", Fixture.date(1970, 1, 1, 0, 0, in: .gmt).addingTimeInterval(-1)),
        ("the start of 3000", Fixture.date(3000, 1, 1, 0, 0, in: .gmt)),
        ("distant past", Date.distantPast),
        ("distant future", Date.distantFuture),
        ("far future", Date(timeIntervalSinceReferenceDate: 1e15)),
        ("largest finite", Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude)),
    ] as [(String, Date)])
    func `dates that cannot be right show the placeholder`(name _: String, date: Date) {
        let formatter = Fixture.usEnglish
        #expect(formatter.clockTime(date) == SightFormatter.placeholder)
        #expect(formatter.timestamp(date, now: Fixture.now) == SightFormatter.placeholder)
        #expect(formatter.timestamp(Fixture.now, now: date) == SightFormatter.placeholder)
        #expect(formatter.day(date, now: Fixture.now) == SightFormatter.placeholder)
        #expect(formatter.day(Fixture.now, now: date) == SightFormatter.placeholder)
    }

    /// The first and last seconds inside the bounds still format.
    @Test func `the first and last dates in range format`() {
        let formatter = Fixture.formatter("en_US", timeZone: .gmt)
        let first = Fixture.date(1970, 1, 1, 0, 0, in: .gmt)
        let last = Fixture.date(3000, 1, 1, 0, 0, in: .gmt).addingTimeInterval(-1)
        #expect(formatter.clockTime(first) == "12:00\(Fixture.beforeMeridiem)AM")
        #expect(formatter.day(first, now: Fixture.now) == "Jan 1, 1970")
        #expect(formatter.clockTime(last) == "11:59\(Fixture.beforeMeridiem)PM")
        #expect(formatter.day(last, now: Fixture.now) == "Dec 31, 2999")
        #expect(formatter.day(first, now: first) == "Today")
        #expect(formatter.timestamp(last.addingTimeInterval(-60), now: last) == "1 min ago")
    }

    /// 00:30 on 2 December in Pacific time is already the evening of 2 December in Tokyo, where
    /// "now" (10:02 Pacific) is 03:02 on 3 December.
    @Test func `today and yesterday are read in the time zone given`() {
        let date = Fixture.date(2026, 12, 2, 0, 30, in: Fixture.pacific)
        #expect(Fixture.formatter(timeZone: Fixture.pacific).day(date, now: Fixture.now) == "Today")
        #expect(Fixture.formatter(timeZone: Fixture.tokyo).day(date, now: Fixture.now) == "Yesterday")
    }
}
