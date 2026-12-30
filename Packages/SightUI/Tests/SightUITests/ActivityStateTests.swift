// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The pure rules of B3 and F2 (views.md §13.8): which chip keeps which line and how many, how entries fall into
/// groups and what each header says, which F2 state each case is in, and the words of a gap's line. All with the fixed
/// formatter (US English, UTC), at 10:02 on Wednesday 2 December 2026.
struct ActivityStateTests {
    static let formatter = FixedRendering.formatter
    static let now = ActivitySamples.now

    static func line(_ id: UInt64, secondsAgo: TimeInterval, _ notice: ActivityLine.Notice? = nil) -> ActivityLine {
        ActivityLine(
            id: .init(id), actor: .agent, text: "Zed talked to GitHub.", names: [0 ..< 3], spoken: "Zed",
            time: now.addingTimeInterval(-secondsAgo), notice: notice
        )
    }

    static func timeline(_ lines: [ActivityLine], gaps: [ActivityGapLine] = [], offline: Bool = false)
        -> ActivityTimeline
    {
        ActivityTimeline(lines: lines, now: now, depth: .glance, gaps: gaps, isOffline: offline)
    }

    /// A 4× timeline of `count` of the sample rows, the newest, all of today.
    static func table(_ count: Int, gaps: [ActivityGapLine] = [], offline: Bool = false) -> ActivityTimeline {
        ActivityTimeline(
            lines: [], rows: Array(ActivityTableSamples.rows.prefix(count)), now: now, depth: .detail, gaps: gaps,
            isOffline: offline
        )
    }

    static func headings(_ entries: [ActivityEntry]) -> [String] {
        ActivityGroups.make(entries, now: now, calendar: formatter.calendar).map {
            $0.heading(now: now, formatter: formatter)
        }
    }

    // MARK: Chips

    /// A line belongs to a chip by its notice alone: New keeps "New:", Held and stopped keeps "Held:" and "Stopped:",
    /// All keeps every line.
    @Test func `chip membership is by notice`() {
        let notices: [ActivityLine.Notice?] = [nil, .new, .held, .stopped]
        #expect(notices.map(ActivityFilter.all.includes) == [true, true, true, true])
        #expect(notices.map(ActivityFilter.new.includes) == [false, true, false, false])
        #expect(notices.map(ActivityFilter.heldAndStopped.includes) == [false, false, true, true])
        #expect(ActivityFilter.allCases == [.all, .new, .heldAndStopped], "no Agents chip")
        #expect(ActivityFilter.allCases.map(\.name) == ["All", "New", "Held and stopped"])
    }

    /// The counts are made once with the timeline; a chip with no line is disabled, All never is, and a chip chosen
    /// that keeps no line gives way to All.
    @Test func `the chips count their lines, and one with none is disabled`() {
        let counts = ActivitySamples.timeline.counts
        #expect(counts == [.all: 9, .new: 1, .heldAndStopped: 1])
        let lines = [
            Self.line(1, secondsAgo: 5, .held), Self.line(2, secondsAgo: 9, .stopped), Self.line(3, secondsAgo: 1),
        ]
        #expect(Self.timeline(lines).counts == [.all: 3, .new: 0, .heldAndStopped: 2])
        let empty = Self.timeline([]).counts
        #expect(ActivityFilter.allCases.map { $0.isEnabled(empty) } == [true, false, false])
        #expect(ActivityFilter.new.inForce(empty) == .all)
        #expect(ActivityFilter.new.inForce(counts) == .new)
        #expect(ActivitySpoken.chip(.new, counts: empty, formatter: Self.formatter) == "Nothing to show yet")
        #expect(ActivitySpoken.chip(.new, counts: counts, formatter: Self.formatter) == "1 event")
        #expect(ActivitySpoken.chip(.all, counts: counts, formatter: Self.formatter) == "9 events")
    }

    /// A chip shows the lines it keeps and every gap, newest first, a line before a gap at one time.
    @Test func `a chip's entries keep the gaps in their place`() {
        let entries = ActivitySamples.timeline.entries(.all)
        #expect(entries.count == 10)
        #expect(entries.map(\.time) == entries.map(\.time).sorted(by: >))
        guard case .gap = entries[8], case .line = entries[9] else {
            Issue.record("the gap is not between 08:45 and 03:10")
            return
        }
        let new = ActivitySamples.timeline.entries(.new)
        #expect(new.map(\.id) == [ActivityEntry.Key.line(.init(4)), ActivityEntry.Key.gap(ActivitySamples.gaps[0].id)])
    }

    // MARK: Groups (ruling D9)

    /// Today's entries of the last 10 minutes are "Just now", 10 minutes ago included; the rest of today "Earlier
    /// today", midnight included; then each day, named as the formatter names it. An entry dated a little after now is
    /// just now.
    @Test func `group edges`() {
        let times: [TimeInterval] = [-30, 0, 599, 600, 601, 10 * 3600 + 120, 10 * 3600 + 121, 3 * 86400]
        let entries = times.enumerated().map {
            ActivityEntry.line(Self.line(UInt64(10 - $0.offset), secondsAgo: $0.element))
        }
        let groups = ActivityGroups.make(entries, now: Self.now, calendar: Self.formatter.calendar)
        #expect(groups.map { $0.heading(now: Self.now, formatter: Self.formatter) } == [
            "Just now", "Earlier today", "Yesterday", "Nov 29",
        ])
        #expect(groups.map(\.entries.count) == [4, 2, 1, 1])
        #expect(groups.map(\.showsCount) == [false, false, false, false])
        #expect(groups[0].count(formatter: Self.formatter) == "4 events")
        #expect(groups[2].count(formatter: Self.formatter) == "1 event")
        #expect(ActivitySpoken.header(groups[1], now: Self.now, formatter: Self.formatter)
            == SpokenElement(label: "Earlier today", value: "2 events"))
    }

    /// A day of more than 200 entries is grouped by hour, each header showing its count (F2, Very much); 200 is not.
    @Test func `a day of more than 200 entries is grouped by hour`() {
        func day(_ count: Int, from start: TimeInterval) -> [ActivityEntry] {
            (0 ..< count).map { ActivityEntry.line(Self.line(UInt64(count - $0), secondsAgo: start + Double($0) * 30)) }
        }
        #expect(Self.headings(day(200, from: 0)) == ["Just now", "Earlier today"])
        let today = day(201, from: 0)
        #expect(Self.headings(today) == [
            "10:00\u{202F}AM to now", "9:00\u{202F}AM to 10:00\u{202F}AM", "8:00\u{202F}AM to 9:00\u{202F}AM",
        ])
        let groups = ActivityGroups.make(today, now: Self.now, calendar: Self.formatter.calendar)
        #expect(groups.map(\.entries.count) == [5, 120, 76])
        #expect(groups.allSatisfy { $0.showsCount })
        let yesterday = day(201, from: 11 * 3600)
        #expect(Self.headings(yesterday).first == "Yesterday, 11:00\u{202F}PM to 12:00\u{202F}AM")
        #expect(Self.headings(yesterday).last == "Yesterday, 9:00\u{202F}PM to 10:00\u{202F}PM")
    }

    // MARK: F2's states

    /// A state, and the content, banner and closing sentence it should have.
    struct Case {
        let state: ActivityState
        let content: ActivityState.Content
        let offline: Bool
        let complete: Bool

        init(_ state: ActivityState, _ content: ActivityState.Content, _ offline: Bool, _ complete: Bool) {
            self.state = state
            self.content = content
            self.offline = offline
            self.complete = complete
        }
    }

    /// Each case's state, by the rule alone.
    @Test func `the state chosen for each case`() {
        let calendar = Self.formatter.calendar
        func state(_ page: ActivityPage?, depth: Depth = .glance, filter: ActivityFilter = .all) -> ActivityState {
            ActivityState.of(page, depth: depth, filter: filter, calendar: calendar)
        }
        let few = (1 ... 3).map { Self.line(UInt64($0), secondsAgo: Double($0) * 60) }
        let four = few + [Self.line(9, secondsAgo: 600, .new)]
        let lastNight = [Self.line(1, secondsAgo: 11 * 3600)]
        let other = ActivityTimeline(lines: few, now: Self.now, depth: .detail)
        let cases: [Case] = [
            Case(state(nil), .loading, false, false),
            Case(state(ActivitySamples.unavailable), .unavailable, false, false),
            Case(state(.timeline(Self.timeline([]))), .empty, false, false),
            Case(state(.timeline(Self.timeline([], offline: true))), .empty, true, false),
            Case(state(.timeline(other)), .loading, false, false),
            // At 4×, lines worded at 1× are all there is until the rows come.
            Case(state(.timeline(Self.timeline(few)), depth: .detail), .loading, false, false),
            Case(state(.timeline(Self.table(3)), depth: .detail), .table, false, true),
            Case(state(.timeline(Self.table(4)), depth: .detail), .table, false, false),
            Case(state(.timeline(Self.table(3, offline: true)), depth: .detail), .table, true, true),
            Case(state(.timeline(Self.table(3, gaps: ActivitySamples.gaps)), depth: .detail), .table, false, false),
            Case(state(.timeline(Self.table(0)), depth: .detail), .empty, false, false),
            Case(state(.timeline(Self.table(3)), depth: .glance), .loading, false, false),
            Case(state(nil, depth: .detail), .loading, false, false),
            Case(state(ActivitySamples.unavailable, depth: .detail), .unavailable, false, false),
            Case(state(.timeline(ActivityTableSamples.timeline), depth: .detail), .table, false, false),
            // 16× is not offered: nothing is drawn.
            Case(state(ActivitySamples.unavailable, depth: .inspect), .none, false, false),
            Case(state(.timeline(Self.table(3)), depth: .inspect), .none, false, false),
            Case(state(.timeline(Self.timeline(few))), .lines, false, true),
            Case(state(.timeline(Self.timeline(four))), .lines, false, false),
            // Under a chip that filters, the sentence would be said of part of the day: never.
            Case(state(.timeline(Self.timeline(four)), filter: .new), .lines, false, false),
            // A chip that keeps no line gives way to All, so the whole day is shown.
            Case(state(.timeline(Self.timeline(few)), filter: .new), .lines, false, true),
            Case(state(.timeline(Self.timeline(lastNight))), .lines, false, false),
            Case(state(.timeline(Self.timeline(few, offline: true))), .lines, true, true),
            // Beside a gap, which says Sight may not have seen everything: never.
            Case(state(.timeline(Self.timeline([], gaps: ActivitySamples.gaps))), .lines, false, false),
            Case(state(.timeline(ActivitySamples.timeline)), .lines, false, false),
        ]
        for (index, item) in cases.enumerated() {
            #expect(item.state.content == item.content, "case \(index)")
            #expect(item.state.isOffline == item.offline, "case \(index)")
            #expect(item.state.isComplete == item.complete, "case \(index)")
        }
    }

    // MARK: Gaps

    /// A gap's line says what is known in the view's own words, with the gap's clock times, and is placed at its end.
    @Test func `a gap's line says why Sight could not see, and when`() {
        let from = Self.now.addingTimeInterval(-397 * 60)
        let to = Self.now.addingTimeInterval(-141 * 60)
        let words = GapReason.allCases.map { reason in
            ActivityGapLine(from: from, to: to, reason: .known(reason), now: Self.now, formatter: Self.formatter)
        }
        #expect(words.map(\.text) == [
            "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Network visibility was off from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight wasn't looking from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.",
            "Sight may have missed connections from 3:25\u{202F}AM to 7:41\u{202F}AM.",
        ])
        #expect(words.allSatisfy { $0.time == to })
        #expect(ActivitySpoken.gap(words[0], now: Self.now, formatter: Self.formatter)
            == SpokenElement(
                label: "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.", value: "7:41\u{202F}AM"
            ))
    }
}
