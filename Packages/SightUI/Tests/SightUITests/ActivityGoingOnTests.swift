// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What is still connected is never out of sight on a long day (views.md §13.8): an hour that holds a line of it is
/// closed like any past hour, with that line alone in sight, whoever or whatever closed it. Its count is of all that
/// the hour holds.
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

    /// How many seconds ago each line in sight was first seen, by the hours, the newest first.
    private static func inSight(_ groups: [ActivityGroup], _ opened: ActivityOpened, at now: Date) -> [[Int]] {
        groups.map { group in
            group.shown(isOpen: opened.isOpen(group)).map { Int(now.timeIntervalSince($0.time)) }
        }
    }

    @Test func `an hour in which something is still connected starts closed, with that line alone in sight`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        let groups = Self.groups(at: now, goingOn: [60, 1810, 2000, 7200])
        #expect(groups.map(\.goingOnCount) == [1, 2, 1])
        #expect(groups.map(ActivityOpened().isOpen) == [true, false, false])
        let inSight = Self.inSight(groups, ActivityOpened(), at: now)
        #expect(inSight[0].count == 181 && inSight[1...] == [[1810, 2000], [7200]])
        // Each count is of every line the hour holds, whatever is in sight of them.
        #expect(groups.map { $0.count(formatter: Self.formatter) } == ["181 events", "360 events", "359 events"])
        #expect(groups.map(\.folds) == [true, true, true])
    }

    /// Opening the hour shows the rest, and closing it, or the present hour, leaves the line.
    @Test func `what a person opens or closes changes the other lines alone`() throws {
        let now = try Self.moment("2026-12-02T10:30:00Z")
        let groups = Self.groups(at: now, goingOn: [60, 7200])
        var opened = ActivityOpened()
        opened.toggle(groups[2])
        #expect(Self.inSight(groups, opened, at: now)[2].count == 359)
        opened.toggle(groups[2])
        opened.toggle(groups[0])
        #expect(Self.inSight(groups, opened, at: now) == [[60], [], [7200]])
    }

    /// The hour that has passed closes at the next turn of the clock's hour, and what is still connected in it stays.
    @Test func `the top of an hour hides nothing that is still connected`() throws {
        let ten = try Self.moment("2026-12-02T10:00:00Z")
        // It is 12:20, and the connection was first seen at 11:20.
        let now = ten.addingTimeInterval(8400)
        let groups = Self.groups(at: now, goingOn: [3600])
        var opened = ActivityOpened()
        opened.moveOn(from: ten.addingTimeInterval(3600))
        #expect(groups.map(opened.isOpen) == [true, true, false, false])
        opened.moveOn(from: ten.addingTimeInterval(7200))
        #expect(groups.map(opened.isOpen) == [true, false, false, false])
        #expect(Self.inSight(groups, opened, at: now)[1] == [3600])
    }

    // MARK: What a closed hour counts

    /// Other things stay in sight under a closed hour too: a gap in what Sight saw, and a line that is worth a look.
    /// Neither says that anything is connected, so the hour's header does not.
    @Test func `an hour with a gap and a notice in sight, and nothing connected, says nothing of connections`() throws {
        let (hour, now) = try (Self.moment("2026-12-02T08:00:00Z"), Self.moment("2026-12-02T10:30:00Z"))
        func line(_ id: UInt64, _ notice: ActivityLine.Notice? = nil, isGoingOn: Bool = false) -> ActivityEntry {
            .line(ActivityLine(
                id: .init(id), actor: .agent, text: "Zed", names: [], spoken: "Zed",
                time: hour.addingTimeInterval(Double(id) * 60), notice: notice, isGoingOn: isGoingOn
            ))
        }
        let gap = ActivityEntry.gap(ActivityGapLine(
            from: hour.addingTimeInterval(1800), to: hour.addingTimeInterval(2400), reason: .known(.notRunning),
            now: now, formatter: Self.formatter
        ))
        let over = [gap, line(4), line(3, .new), line(2, .stopped), line(1)]
        for (entries, inSight, value) in [
            (over, 3, "4 events, Collapsed"),
            (over + [line(0, isGoingOn: true)], 4, "5 events, 1 still connected, Collapsed"),
        ] {
            let group = ActivityGroup(
                title: .hour(start: hour, end: hour.addingTimeInterval(3600), day: nil), entries: entries
            )
            #expect(group.shown(isOpen: false).count == inSight)
            #expect(ActivitySpoken.header(group, now: now, formatter: Self.formatter, isOpen: false).value == value)
        }
    }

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
