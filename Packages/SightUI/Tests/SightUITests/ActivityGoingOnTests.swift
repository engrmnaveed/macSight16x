// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What is still connected is never out of sight on a long day (views.md §13.8): an hour that holds a line of it starts
/// open, past or not, the top of an hour does not close it, and an hour closed by hand still shows the line.
struct ActivityGoingOnTests {
    private static let formatter = ActivityStateTests.formatter

    private static func moment(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// The hours of 900 lines ten seconds apart, the newest at `now`, with the lines that are still going on by how
    /// many seconds ago each was first seen.
    private static func groups(at now: Date, goingOn: Set<Int> = []) -> [ActivityGroup] {
        let entries = (0 ..< 900).map { place in
            ActivityEntry.line(ActivityLine(
                id: .init(UInt64(900 - place)), actor: .other, text: "Zed", names: [], spoken: "Zed",
                time: now.addingTimeInterval(-Double(place) * 10), isGoingOn: goingOn.contains(place * 10)
            ))
        }
        return ActivityGroups.make(entries, now: now, calendar: formatter.calendar)
    }

    @Test func `an hour in which something is still connected starts open`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        #expect(Self.groups(at: now).map(ActivityOpened().isOpen) == [true, false, false])
        #expect(Self.groups(at: now, goingOn: [7200]).map(ActivityOpened().isOpen) == [true, false, true])
        #expect(Self.groups(at: now, goingOn: [60]).map(ActivityOpened().isOpen) == [true, false, false])
        #expect(Self.groups(at: now, goingOn: [60, 1810, 7200]).map(\.goingOnCount) == [1, 1, 1])
    }

    /// The hour that has passed closes at the next turn of the clock's hour; one with something still connected in it
    /// does not, however many turns go by.
    @Test func `the top of an hour closes no hour in which something is still connected`() throws {
        let ten = try Self.moment("2026-12-02T10:00:00Z")
        var opened = ActivityOpened()
        for turn in 0 ..< 3 {
            opened.moveOn(from: ten.addingTimeInterval(Double(turn - 1) * 3600))
        }
        // It is 12:20, and the connection was first seen at 10:20.
        let now = ten.addingTimeInterval(8400)
        #expect(Self.groups(at: now).map(opened.isOpen) == [true, true, false, false])
        #expect(Self.groups(at: now, goingOn: [7200]).map(opened.isOpen) == [true, true, true, false])
    }

    /// Where the connection is over, or its line has moved to a newer hour, the lines a person may be reading do not
    /// close under them: the hour closes when the clock's hour turns.
    @Test func `an hour in which nothing is connected any more closes when the clock's hour turns`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        var opened = ActivityOpened()
        let before = Self.groups(at: now, goingOn: [7200])
        opened.stayOpen(Set(before.filter { $0.goingOnCount > 0 }.compactMap(\.hour)))
        #expect(Self.groups(at: now).map(opened.isOpen) == [true, false, true])
        try opened.moveOn(from: Self.moment("2026-12-02T10:00:00Z"))
        #expect(Self.groups(at: now).map(opened.isOpen) == [true, false, false])
    }

    /// What the person did holds; the line itself stays in sight, as a gap's does, so nothing hides what is connected.
    @Test func `an hour closed by hand stays closed and still shows what is connected`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        let groups = Self.groups(at: now, goingOn: [7200])
        var opened = ActivityOpened()
        opened.toggle(groups[2])
        #expect(groups.map(opened.isOpen) == [true, false, false])
        try opened.stayOpen([#require(groups[2].hour)])
        try opened.moveOn(from: Self.moment("2026-12-02T10:00:00Z"))
        #expect(!opened.isOpen(groups[2]))
        let shown = groups[2].shown(isOpen: false)
        #expect(shown.map(\.time) == [now.addingTimeInterval(-7200)] && groups[2].folds)
        #expect(groups[2].lineCount > 1, "and the count is of every line")
    }

    // MARK: What a closed hour counts

    /// A closed hour's count is of all its lines, a session's start among them, whose time is not right to the second.
    @Test func `a session's start put away with its hour is in the hour's count`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        // A session's start has an identity of its own kind, above every connection's.
        let start: UInt64 = 1 << 63
        let lines: [ActivityLine] = (0 ..< 900).map { place in
            let isStart = place == 300
            return ActivityLine(
                id: ActivityLine.Identity(isStart ? start : UInt64(900 - place)), actor: .agent,
                text: isStart ? "Zed started." : "Zed", names: [], spoken: "Zed",
                time: now.addingTimeInterval(-Double(place) * 10), isToTheSecond: !isStart
            )
        }
        func hours(_ lines: [ActivityLine]) -> [ActivityGroup] {
            ActivityGroups.make(lines.map(ActivityEntry.line), now: now, calendar: Self.formatter.calendar)
        }
        let (with, without) = (hours(lines), hours(lines.filter(\.isToTheSecond)))
        #expect(!ActivityOpened().isOpen(with[1]) && with[1].shown(isOpen: false).isEmpty)
        #expect(with.map { $0.count(formatter: Self.formatter) } == ["181 events", "360 events", "359 events"])
        #expect(without.map { $0.count(formatter: Self.formatter) } == ["181 events", "359 events", "359 events"])
        #expect(ActivitySpoken.header(with[1], now: now, formatter: Self.formatter, isOpen: false).value
            == "360 events, Collapsed")
    }
}
