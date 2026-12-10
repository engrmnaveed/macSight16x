// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// The day a data file says it was updated, which moved from the agent registry to SightCore in M2-09.
@Suite("The day of a data file")
struct DataFileDateTests {
    static let days: [(String, [Int])] = [
        ("2026-12-10", [2026, 12, 10]),
        ("1970-01-01", [1970, 1, 1]),
        ("9999-12-31", [9999, 12, 31]),
        ("2024-02-29", [2024, 2, 29]),
        ("2000-02-29", [2000, 2, 29]),
        ("2026-04-30", [2026, 4, 30]),
    ]

    @Test(arguments: days)
    func `a real day written year, month and day is read`(_ text: String, parts: [Int]) throws {
        let date = try #require(DataFileDate(text: text))

        #expect([date.year, date.month, date.day] == parts)
    }

    static let notDays = [
        "2026-02-29", "1900-02-29", "2026-04-31", "2026-13-01", "2026-00-10", "2026-12-00", "2026-12-32",
        "1969-12-31", "26-12-10", "2026/12/10", "2026-12-10T00:00:00Z", "", "2026-1-10", " 2026-12-1",
        "2026-12-1a", "+026-12-10", "２０２６-12-10",
    ]

    @Test(arguments: notDays)
    func `anything else is not a day`(_ text: String) {
        #expect(DataFileDate(text: text) == nil)
    }

    @Test func `days are ordered by year, month and day, and the earliest is 1 January 1970`() throws {
        let earlier = try #require(DataFileDate(text: "2026-01-31"))
        let later = try #require(DataFileDate(text: "2026-02-01"))
        let first = try #require(DataFileDate(text: "1970-01-01"))

        #expect(earlier < later)
        #expect(!(later < earlier))
        #expect(DataFileDate.earliest == first)
        #expect(DataFileDate.earliest < earlier)
    }
}
