// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The hours a long day is told by (views.md §13.8): which hour a line stands in, what a closed hour still shows, and
/// which hours and lines are open.
struct ActivityHoursTests {
    typealias State = ActivityStateTests

    private static let formatter = State.formatter
    private static let now = State.now

    /// A name in words, as an hour's header takes it.
    private static func names(_ text: String) -> ActivityCellText {
        ActivityCellText(text: text, names: [], spoken: text, style: .caption)
    }

    private static func groups(
        _ entries: [ActivityEntry],
        programs: [Date: ActivityCellText] = [:]
    ) -> [ActivityGroup] {
        ActivityGroups.make(entries, now: now, calendar: formatter.calendar, programs: programs)
    }

    /// `count` lines half a minute apart, the newest now.
    private static func lines(_ count: Int) -> [ActivityLine] {
        (0 ..< count).map { State.line(UInt64(count - $0), secondsAgo: Double($0) * 30) }
    }

    private static func moment(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    // MARK: Which hour a line stands in

    /// Whoever names the programs of an hour and the timeline's own headers must put each line in the same hour.
    @Test(arguments: [200, 201, 420]) func `the hours asked for are those the headers stand over`(count: Int) {
        // Twenty lines of the day before, which is too short to be told by hour.
        let earlier = (0 ..< 20).map { State.line(UInt64(1000 - $0), secondsAgo: 11 * 3600 + Double($0) * 30) }
        let lines = Self.lines(count) + earlier
        let starts = ActivityHours.starts(of: lines.map(\.time), now: Self.now, calendar: Self.formatter.calendar)
        var headed: [ActivityLine.Identity: Date?] = [:]
        for group in Self.groups(lines.map(ActivityEntry.line)) {
            for case let .line(line) in group.entries {
                headed.updateValue(group.hour, forKey: line.id)
            }
        }
        #expect(starts.count == lines.count)
        let today = zip(lines, starts).prefix(count)
        #expect(today.allSatisfy { headed[$0.0.id] == .some($0.1) })
        #expect(today.allSatisfy { ($0.1 != nil) == (count > 200) })
        #expect(starts.suffix(20).allSatisfy { $0 == nil })
    }

    /// A clock a little ahead: the line is of the hour that holds now, whose header says "to now".
    @Test func `a line dated after now is of the present hour`() throws {
        let now = try Self.moment("2026-12-02T09:59:50Z")
        let time = now.addingTimeInterval(30)
        let hour = ActivityHours.hour(of: time, now: now, calendar: Self.formatter.calendar)
        #expect(try hour.start == Self.moment("2026-12-02T09:00:00Z"))
        let lines = [time] + (0 ..< 201).map { now.addingTimeInterval(-Double($0)) }
        let starts = ActivityHours.starts(of: lines, now: now, calendar: Self.formatter.calendar)
        #expect(Set(starts) == [hour.start])
    }

    /// The hour that comes twice in autumn is two groups, each with its own lines, as each program's lines are.
    @Test func `the hour that comes twice in autumn is two groups`() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let formatter = SightFormatter(
            locale: Self.formatter.locale, calendar: Calendar(identifier: .gregorian), timeZone: zone
        )
        let first = try Self.moment("2026-11-01T05:00:00Z")
        let now = first.addingTimeInterval(2 * 3600 + 60)
        let entries = (0 ..< 240).map { place in
            ActivityEntry.line(ActivityLine(
                id: .init(UInt64(240 - place)), actor: .other, text: "Zed", names: [], spoken: "Zed",
                time: first.addingTimeInterval(7199 - Double(place) * 30)
            ))
        }
        let groups = ActivityGroups.make(entries, now: now, calendar: formatter.calendar)
        #expect(groups.map(\.entries.count) == [120, 120])
        #expect(Set(groups.map(\.id)).count == 2)
        #expect(groups.map { $0.heading(now: now, formatter: formatter) } == [
            "1:00\u{202F}AM to 2:00\u{202F}AM", "1:00\u{202F}AM to 1:00\u{202F}AM",
        ])
    }

    // MARK: What folds, and what a closed hour shows

    /// Only an hour folds, and only one with a line that a closed hour does not show.
    @Test func `only an hour with lines to put away folds`() {
        #expect(Self.groups(Self.lines(200).map(ActivityEntry.line)).map(\.folds) == [false, false])
        #expect(Self.groups(Self.lines(201).map(ActivityEntry.line)).map(\.folds) == [true, true, true])
        let notable = (0 ..< 201).map { ActivityEntry.line(State.line(UInt64($0), secondsAgo: Double($0) * 30, .new)) }
        #expect(Self.groups(notable).allSatisfy { $0.hour != nil && !$0.folds })
        let gap = ActivityEntry.gap(State.gap(from: 7000, to: 6500))
        #expect(gap.staysInSight)
    }

    /// A closed hour never hides that Sight could not see, or a line that is worth a look; it counts every line.
    @Test func `a closed hour keeps its gaps and what is worth a look in sight`() throws {
        var lines = Self.lines(201)
        lines[130] = State.line(500, secondsAgo: 3900, .stopped)
        let gap = State.gap(from: 4000, to: 3910)
        let entries = State.timeline(lines, gaps: [gap]).entries(.all)
        let groups = Self.groups(entries)
        let hour = try #require(groups.first { $0.entries.contains(.gap(gap)) })
        #expect(hour.folds && hour.shown(isOpen: true) == hour.entries)
        #expect(hour.shown(isOpen: false) == [.line(lines[130]), .gap(gap)])
        #expect(hour.count(formatter: Self.formatter) == "\(hour.entries.count - 1) events")
        let whole = Self.groups(Self.lines(3).map(ActivityEntry.line))
        #expect(whole.allSatisfy { $0.shown(isOpen: false) == $0.entries }, "what does not fold is always whole")
    }

    /// A chip that filters keeps only lines worth a look, which no hour hides: the names of a whole hour's programs
    /// never stand over some of its lines.
    @Test func `under a chip that filters nothing folds`() {
        let lines = (0 ..< 450).map { place in
            State.line(UInt64(450 - place), secondsAgo: Double(place) * 20, place.isMultiple(of: 2) ? .new : nil)
        }
        let timeline = State.timeline(lines)
        for filter in ActivityFilter.allCases where filter != .all {
            #expect(Self.groups(timeline.entries(filter)).allSatisfy { !$0.folds })
        }
        #expect(
            Self.groups(timeline.entries(.new)).allSatisfy { $0.hour != nil },
            "and it is told by hour all the same"
        )
        #expect(Self.groups(timeline.entries(.all)).map(\.folds) == [true, true, true, true])
    }

    /// Each hour's header is given the programs of that hour, and a day before the names of its own.
    @Test func `each hour has the names given for it`() {
        let calendar = Self.formatter.calendar
        let lines = Self.lines(201)
        let hours = Set(ActivityHours.starts(of: lines.map(\.time), now: Self.now, calendar: calendar)
            .compactMap(\.self))
        let programs = Dictionary(uniqueKeysWithValues: hours.map { ($0, Self.names(Self.formatter.clockTime($0))) })
        let groups = Self.groups(lines.map(ActivityEntry.line), programs: programs)
        #expect(groups.map(\.programs?.spoken) == ["10:00\u{202F}AM", "9:00\u{202F}AM", "8:00\u{202F}AM"])
        #expect(Self.groups(Self.lines(3).map(ActivityEntry.line), programs: programs)
            .allSatisfy { $0.programs == nil })
    }

    // MARK: What is open

    /// To begin with the present hour is open and past ones are closed; what the person did holds for each.
    @Test func `the present hour starts open and past hours closed`() {
        let groups = Self.groups(Self.lines(201).map(ActivityEntry.line))
        var opened = ActivityOpened()
        #expect(groups.map(opened.isOpen) == [true, false, false])
        opened.toggle(groups[0])
        opened.toggle(groups[2])
        #expect(groups.map(opened.isOpen) == [false, false, true])
        opened.toggle(groups[2])
        #expect(groups.map(opened.isOpen) == [false, false, false])
        let whole = Self.groups(Self.lines(3).map(ActivityEntry.line))
        #expect(whole.allSatisfy { opened.isOpen($0) })
    }

    /// The lines a person is reading do not close under them when the clock's hour turns, unless they had closed the
    /// hour; and only the last hour is left open so, or a page on screen all day would end with every hour open.
    @Test func `the hour that has just passed stays as it was, and only that one`() throws {
        func groups(at now: Date) -> [ActivityGroup] {
            let entries = (0 ..< 900).map { place in
                ActivityEntry.line(ActivityLine(
                    id: .init(UInt64(900 - place)), actor: .other, text: "Zed", names: [], spoken: "Zed",
                    time: now.addingTimeInterval(-Double(place) * 10)
                ))
            }
            return ActivityGroups.make(entries, now: now, calendar: Self.formatter.calendar)
        }
        let ten = try Self.moment("2026-12-02T10:00:00Z")
        var opened = ActivityOpened()
        opened.moveOn(from: ten)
        #expect(groups(at: ten.addingTimeInterval(3660)).prefix(3).map(opened.isOpen) == [true, true, false])
        opened.moveOn(from: ten.addingTimeInterval(3600))
        #expect(groups(at: ten.addingTimeInterval(7260)).prefix(3).map(opened.isOpen) == [true, true, false])
        var closed = ActivityOpened()
        try closed.toggle(#require(groups(at: ten.addingTimeInterval(3000)).first))
        closed.moveOn(from: ten)
        #expect(groups(at: ten.addingTimeInterval(3660)).prefix(3).map(closed.isOpen) == [true, false, false])
    }

    /// A line opens by what stays while connections join it, and one with nothing to open to never is open.
    @Test func `a line stays open whatever joins it`() {
        func line(_ id: UInt64, row: UInt64, _ addresses: ActivityAddresses?) -> ActivityLine {
            ActivityLine(
                id: .init(id), actor: .agent, text: "Zed", names: [], spoken: "Zed", time: Self.now,
                rowID: .init(row), addresses: addresses
            )
        }
        let addresses = ActivitySamples.claudeAddresses
        var opened = ActivityOpened()
        opened.toggle(line(7, row: 90, addresses))
        #expect(opened.isOpen(line(7, row: 90, addresses)))
        #expect(opened.isOpen(line(3, row: 90, addresses)), "one that opened before its first joined it")
        #expect(!opened.isOpen(line(7, row: 91, addresses)), "another line")
        #expect(!opened.isOpen(line(7, row: 90, nil)), "nothing to open to")
        #expect(ActivityEntry.line(line(7, row: 90, nil)).id == ActivityEntry.line(line(3, row: 90, nil)).id)
        opened.toggle(line(3, row: 90, addresses))
        #expect(!opened.isOpen(line(7, row: 90, addresses)))
        #expect(State.line(5, secondsAgo: 0).rowID == .init(5), "a line of one connection is its own row")
    }
}
