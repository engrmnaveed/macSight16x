// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// Which day a read is of (views.md §15.4): the date where the Mac is, by the calendar the words are made with. A read
/// on another date than the last one begins the day again, whether the time went on, went back or moved with the Mac.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkFeedDateTests {
    /// Two reads, one after the other, and whether the second is of another day.
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        var calendar = Calendar.Identifier.gregorian
        /// Where the Mac is at the first read, and at the second where that is another place.
        let zone: String
        var movedTo: String?
        /// When they are, as a clock in Greenwich has it.
        let read: String
        let again: String
        let isAnotherDay: Bool

        var testDescription: String {
            what
        }
    }

    /// Reads twice with one feed, and says whether the page went before the second read, and what the source was asked.
    private static func expect(
        _ row: Case, by calendar: Calendar, in zone: TimeZone, moved: (String) -> Void = { _ in }
    ) async throws {
        let base = ActivityDemoTests.context
        let first = try Date(row.read, strategy: .iso8601)
        let clock = ActivityFeedTests.Clock(first)
        let source = ScriptedLedger([{ .onward($0, in: NetworkDay.book(midnight: first), mark: 1, []) }])
        let feed = NetworkDay.feed(
            context: SentenceContext(
                reserved: base.reserved, suffixes: base.suffixes,
                formatter: SightFormatter(locale: base.formatter.locale, calendar: calendar, timeZone: zone)
            ),
            clock: clock, source.inputs
        )
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page != nil, "\(row.what)")
        try clock.set(Date(row.again, strategy: .iso8601))
        if let place = row.movedTo {
            moved(place)
        }
        feed.refresh()
        #expect((feed.page == nil) == row.isAnotherDay, "\(row.what)")
        await feed.settle()
        #expect(source.marks == (row.isAnotherDay ? [nil, nil] : [nil, 1]), "\(row.what)")
    }

    // MARK: - In one place

    /// Each side of Greenwich, about midnight there and about midnight in Greenwich.
    nonisolated static let sidesOfGreenwich = [
        Case(
            what: "Los Angeles, 23:50 and 00:10, one date in Greenwich", zone: "America/Los_Angeles",
            read: "2026-12-24T07:50:00Z", again: "2026-12-24T08:10:00Z", isAnotherDay: true
        ),
        Case(
            what: "Los Angeles, 15:50 and 16:10, two dates in Greenwich", zone: "America/Los_Angeles",
            read: "2026-12-23T23:50:00Z", again: "2026-12-24T00:10:00Z", isAnotherDay: false
        ),
        Case(
            what: "Tokyo, 23:50 and 00:10, one date in Greenwich", zone: "Asia/Tokyo",
            read: "2026-12-24T14:50:00Z", again: "2026-12-24T15:10:00Z", isAnotherDay: true
        ),
        Case(
            what: "Tokyo, 08:50 and 09:10, two dates in Greenwich", zone: "Asia/Tokyo",
            read: "2026-12-23T23:50:00Z", again: "2026-12-24T00:10:00Z", isAnotherDay: false
        ),
    ]

    nonisolated static let farApart = [
        Case(
            what: "the clock set back over midnight", zone: "America/Los_Angeles",
            read: "2026-12-24T08:10:00Z", again: "2026-12-24T07:50:00Z", isAnotherDay: true
        ),
        Case(
            what: "the clock set back on one day", zone: "America/Los_Angeles",
            read: "2026-12-24T20:00:00Z", again: "2026-12-24T09:00:00Z", isAnotherDay: false
        ),
        Case(
            what: "the same day of the next month", zone: "Asia/Tokyo",
            read: "2026-11-24T03:00:00Z", again: "2026-12-24T03:00:00Z", isAnotherDay: true
        ),
        Case(
            what: "the same day of the next year", zone: "Asia/Tokyo",
            read: "2025-12-24T03:00:00Z", again: "2026-12-24T03:00:00Z", isAnotherDay: true
        ),
        Case(
            what: "24 hours apart on a day of 25", zone: "America/Los_Angeles",
            read: "2026-11-01T07:30:00Z", again: "2026-11-02T07:30:00Z", isAnotherDay: false
        ),
        // The sixth month of 2025 came twice: its first day was 25 June, and 25 July again.
        Case(
            what: "the same day of a month that comes twice", calendar: .chinese, zone: "Asia/Shanghai",
            read: "2025-06-25T04:00:00Z", again: "2025-07-25T04:00:00Z", isAnotherDay: true
        ),
    ]

    @Test(arguments: sidesOfGreenwich + farApart)
    func `the day is the date where the Mac is`(_ row: Case) async throws {
        let zone = try #require(TimeZone(identifier: row.zone))
        try await Self.expect(row, by: Calendar(identifier: row.calendar), in: zone)
    }

    /// A clock set a day wrong, and put right a minute later: the page goes both times, and the day is read again from
    /// its start, so that what was read of the wrong day does not stay up.
    @Test func `a clock set wrong and then put right begins the day again each time`() async {
        let source = ScriptedLedger([{ .onward($0, mark: 1, []) }])
        let clock = ActivityFeedTests.Clock(NetworkDay.at(10, 0))
        let feed = NetworkDay.feed(clock: clock, source.inputs)
        feed.setShown(true)
        await feed.settle()
        for moment in [NetworkDay.at(24 + 10, 1), NetworkDay.at(10, 2)] {
            #expect(feed.page != nil)
            clock.set(moment)
            feed.refresh()
            #expect(feed.page == nil)
            await feed.settle()
        }
        #expect(feed.page != nil && source.marks == [nil, nil, nil])
    }

    // MARK: - On the way

    /// The person flies with Sight running. What was read on the date of one place is not the day of another.
    nonisolated static let flights = [
        Case(
            what: "Tokyo at 10:00 on the 24th, Los Angeles on the 23rd",
            zone: "Asia/Tokyo", movedTo: "America/Los_Angeles",
            read: "2026-12-24T01:00:00Z", again: "2026-12-24T01:01:00Z", isAnotherDay: true
        ),
        Case(
            what: "Los Angeles at 22:30, New York after midnight",
            zone: "America/Los_Angeles", movedTo: "America/New_York",
            read: "2026-12-24T06:30:00Z", again: "2026-12-24T06:31:00Z", isAnotherDay: true
        ),
        Case(
            what: "Berlin and London on one date", zone: "Europe/Berlin", movedTo: "Europe/London",
            read: "2026-12-24T09:00:00Z", again: "2026-12-24T09:01:00Z", isAnotherDay: false
        ),
        Case(
            what: "Tokyo and Los Angeles seventeen hours later, on one date",
            zone: "Asia/Tokyo", movedTo: "America/Los_Angeles",
            read: "2026-12-24T01:00:00Z", again: "2026-12-24T18:00:00Z", isAnotherDay: false
        ),
    ]

    @Test func `in another time zone the day is the date there`() async {
        // The time zone is the whole process's, so it changes in a process of its own.
        await #expect(processExitsWith: .success) {
            try await NetworkFeedDateTests.expectTheDateOfEachPlace()
        }
    }

    /// With a calendar and a time zone that follow the Mac's, as the app's do.
    private static func expectTheDateOfEachPlace() async throws {
        for row in flights {
            LedgerKeeperRowTests.move(to: row.zone)
            try await expect(row, by: .autoupdatingCurrent, in: .autoupdatingCurrent) {
                LedgerKeeperRowTests.move(to: $0)
            }
        }
    }
}
