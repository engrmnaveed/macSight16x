// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct SightFormatterDurationTests {
    /// Every duration in the copy guide.
    @Test(arguments: [
        (50 * 60, "50 min"), // "was working for 50 min"
        (2 * 3600 + 5 * 60, "2 h 5 min"),
        (19 * 86400, "19 days"), // "Always on · 19 days"
        (43 * 60, "43 min"), // "Zoom used your microphone for 43 min."
        (22 * 60, "22 min"), // "Idle 22 min"
        (5 * 3600 + 12 * 60, "5 h 12 min"), // battery, "5 h 12 min left"
        (10 * 60, "10 min"), // recording limit, E6
        (90 * 86400, "90 days"), // "hasn't in 90 days"
        (7 * 86400, "7 days"), // learning period, D4 and E4
        (30 * 86400, "30 days"), // "Keep activity for (30 days)"
        (60, "1 min"), // "1 min ago"
        (3 * 60, "3 min"), // "3 min ago"
        (12, "12 seconds"), // "12 seconds earlier"
        (30, "30 seconds"), // hold timeout, E4
        (1, "1 second"), // "Update every (1 second)"
    ] as [(Int64, String)])
    func `copy guide examples`(seconds: Int64, expected: String) {
        #expect(Fixture.usEnglish.duration(.seconds(seconds)) == expected)
    }

    /// Durations count whole units and never round up, so 59.9 minutes is "59 min", not "60 min".
    @Test(arguments: [
        (.zero, "0 seconds"),
        (.milliseconds(999), "0 seconds"),
        (.seconds(1), "1 second"),
        (.milliseconds(1999), "1 second"),
        (.milliseconds(59999), "59 seconds"),
        (.seconds(60), "1 min"),
        (.seconds(119), "1 min"),
        (.seconds(120), "2 min"),
        (.milliseconds(3_599_999), "59 min"),
        (.seconds(3600), "1 h"),
        (.seconds(3659), "1 h"),
        (.seconds(3660), "1 h 1 min"),
        (.seconds(7200), "2 h"),
        (.seconds(86399), "23 h 59 min"),
        (.seconds(86400), "1 day"),
        (.seconds(172_799), "1 day"),
        (.seconds(172_800), "2 days"),
        (.seconds(1000 * 86400), "1,000 days"),
        (.seconds(Int64.max), "106,751,991,167,300 days"),
    ] as [(Duration, String)])
    func `boundaries and very large values`(duration: Duration, expected: String) {
        #expect(Fixture.usEnglish.duration(duration) == expected)
    }

    @Test(arguments: [.seconds(-1), .milliseconds(-1), .seconds(Int64.min)] as [Duration])
    func `negative durations show the placeholder`(duration: Duration) {
        #expect(Fixture.usEnglish.duration(duration) == SightFormatter.placeholder)
    }

    @Test func `grouping follows the locale`() {
        #expect(Fixture.formatter("de_DE").duration(.seconds(1000 * 86400)) == "1.000 days")
    }

    /// Whole years of 365 days are years, and everything else reads as any other duration.
    @Test(arguments: [
        (.seconds(600), "10 min"),
        (.seconds(48 * 3600), "2 days"),
        (.seconds(30 * 86400), "30 days"),
        (.seconds(31 * 86400), "31 days"),
        (.seconds(364 * 86400), "364 days"),
        (.seconds(365 * 86400), "1 year"),
        (.seconds(365 * 86400) + .milliseconds(1), "365 days"),
        (.seconds(366 * 86400), "366 days"),
        (.seconds(730 * 86400), "2 years"),
        (.zero, "0 seconds"),
        (.seconds(-365 * 86400), SightFormatter.placeholder),
    ] as [(Duration, String)])
    func `how long something is kept`(time: Duration, expected: String) {
        #expect(Fixture.usEnglish.retention(time) == expected)
    }

    /// The hold countdown, "Stops by itself in 0:24". It counts up to the next whole second, and
    /// time already past reads 0:00.
    @Test(arguments: [
        (.seconds(24), "0:24"),
        (.milliseconds(23200), "0:24"),
        (.milliseconds(1), "0:01"),
        (.zero, "0:00"),
        (.seconds(-3), "0:00"),
        (.seconds(Int64.min), "0:00"),
        (.milliseconds(59500), "1:00"),
        (.seconds(600), "10:00"),
        (.seconds(3599), "59:59"),
        (.seconds(3600), "1:00:00"),
        (.seconds(3661), "1:01:01"),
        (.seconds(100 * 3600), "100:00:00"),
    ] as [(Duration, String)])
    func `countdown`(remaining: Duration, expected: String) {
        #expect(Fixture.usEnglish.countdown(remaining) == expected)
    }
}
