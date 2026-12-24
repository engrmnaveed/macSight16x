// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The rules of B3 that the review of its fourth piece walked through (views.md §13.8): the closing sentence is said
/// only of the whole day with no gap; the timeline draws what the chip keeps; a chip that keeps no line is never drawn
/// as chosen; a line comes before a gap at one time; headers count lines, never a gap; a gap that starts on an earlier
/// day says the day.
extension ActivityStateTests {
    /// A gap from `from` to `to` seconds before now.
    static func gap(from: TimeInterval, to: TimeInterval, _ reason: GapReason = .fellBehind) -> ActivityGapLine {
        ActivityGapLine(
            from: now.addingTimeInterval(-from), to: now.addingTimeInterval(-to), reason: .known(reason),
            now: now, formatter: formatter
        )
    }

    static func isComplete(_ timeline: ActivityTimeline, _ filter: ActivityFilter) -> Bool {
        ActivityState.of(.timeline(timeline), depth: .glance, filter: filter, calendar: formatter.calendar).isComplete
    }

    /// "That's everything so far today." only when it is true: under All, with no gap, on the whole day's list. The
    /// review's smallest case is one line a minute ago and a gap from 9:57 to 9:59, under All.
    @Test func `the closing sentence is said only of the whole day, with no gap`() {
        let line = Self.line(1, secondsAgo: 60)
        let beside = Self.timeline([line], gaps: [Self.gap(from: 300, to: 180)])
        #expect(!Self.isComplete(beside, .all))
        let day = Self.timeline([line, Self.line(2, secondsAgo: 120, .held)])
        #expect(Self.isComplete(day, .all))
        #expect(!Self.isComplete(day, .heldAndStopped), "one line of two under a chip")
        #expect(Self.isComplete(day, .new), "New keeps no line, so All is in force")
    }

    /// The words may hold nothing that says so: a day whose looks are over, or a gap that has no line yet.
    @Test func `a day in which something may have been missed is never said to be told whole`() {
        let row = ActivityTableSamples.timeline.rows[0]
        for (missed, depth) in [(false, Depth.glance), (true, .glance), (false, .detail), (true, .detail)] {
            let timeline = ActivityTimeline(
                lines: depth == .glance ? [Self.line(1, secondsAgo: 60)] : [], rows: depth == .detail ? [row] : [],
                now: ActivityTableSamples.timeline.now, depth: depth, mayHaveMissed: missed
            )
            let state = ActivityState.of(
                .timeline(timeline), depth: depth, filter: .all, calendar: Self.formatter.calendar
            )
            #expect(state.isComplete == !missed, "\(depth)")
        }
    }

    /// The timeline draws the entries the chip in force keeps, and the closing sentence only under All (M2).
    @MainActor
    @Test func `the timeline draws what the chip keeps`() {
        func drawn(_ timeline: ActivityTimeline, _ filter: ActivityFilter) -> (rows: Int, complete: Bool) {
            let rects = WindowCheck.rects(
                of: ActivityTimelineView(timeline, filter: filter).environment(\.activityTimelineScrolls, false)
            )
            return (rects.keys.count { $0.hasPrefix("row.") && $0.hasSuffix(".line") }, rects["complete"] != nil)
        }
        let sample = ActivitySamples.timeline
        #expect(drawn(sample, .all).rows == 10, "nine lines and the gap")
        #expect(drawn(sample, .new).rows == 2, "the New line and the gap")
        #expect(drawn(sample, .heldAndStopped).rows == 2, "the Stopped line and the gap")
        let few = Self.timeline([Self.line(1, secondsAgo: 60), Self.line(2, secondsAgo: 120, .new)])
        #expect(drawn(few, .all).rows == 2 && drawn(few, .all).complete)
        #expect(drawn(few, .new).rows == 1 && !drawn(few, .new).complete)
    }

    /// A chip chosen that keeps no line is drawn as All; before the first page the choice stands (M7).
    @Test func `a chosen chip that keeps no line is drawn as All`() {
        let none: [ActivityFilter: Int] = [.all: 2, .new: 0, .heldAndStopped: 1]
        #expect(ActivityChips.chosen(.new, counts: none) == .all)
        #expect(ActivityChips.chosen(.heldAndStopped, counts: none) == .heldAndStopped)
        #expect(ActivityChips.chosen(.new, counts: nil) == .new)
    }

    /// The binding the chips give the control reads the chip in force and writes the choice as made (M7): a chosen
    /// chip that keeps no line reads as All, and the choice itself stays.
    @MainActor
    @Test func `the chips' binding reads the chip in force and keeps the choice`() {
        let none: [ActivityFilter: Int] = [.all: 2, .new: 0, .heldAndStopped: 1]
        var choice = ActivityFilter.new
        let selection = Binding { choice } set: { choice = $0 }
        let shown = ActivityChips.shown(selection, counts: none)
        #expect(shown.wrappedValue == .all)
        #expect(ActivityChips.shown(selection, counts: nil).wrappedValue == .new)
        shown.wrappedValue = .heldAndStopped
        #expect(choice == .heldAndStopped)
        #expect(shown.wrappedValue == .heldAndStopped)
        choice = .new
        #expect(shown.wrappedValue == .all, "the choice stays New; the chip in force is All")
    }

    /// At one time, a line comes before a gap: the gap is placed at its end, when Sight could see again (M4).
    @Test func `a line comes before a gap at one time`() {
        let gap = Self.gap(from: 600, to: 300)
        let line = Self.line(1, secondsAgo: 300)
        let entries = Self.timeline([line], gaps: [gap]).entries(.all)
        #expect(entries.map(\.id) == [.line(line.id), .gap(gap.id)])
    }

    /// A header counts its lines, never a gap, as the chips do; a day is grouped by hour past 200 lines, gaps aside
    /// (M3).
    @Test func `a header counts lines, never a gap`() {
        let gap = Self.gap(from: 240, to: 180)
        let entries: [ActivityEntry] = [.line(Self.line(1, secondsAgo: 60)), .gap(gap)]
        let groups = ActivityGroups.make(entries, now: Self.now, calendar: Self.formatter.calendar)
        #expect(groups.map { $0.count(formatter: Self.formatter) } == ["1 event"])
        #expect(ActivitySpoken.header(groups[0], now: Self.now, formatter: Self.formatter).value == "1 event")
        let lines = (0 ..< 200).map { ActivityEntry.line(Self.line(UInt64(200 - $0), secondsAgo: Double($0) * 30)) }
        let headings = Self.headings(lines + [.gap(Self.gap(from: 7000, to: 6500))])
        #expect(headings == ["Just now", "Earlier today"], "200 lines and a gap are not grouped by hour")
    }

    /// A gap that starts on an earlier day than it ends says that day, as a chart's note does; the end's day is its
    /// group's (F5).
    @Test func `a gap from an earlier day says the day`() {
        let overnight = Self.gap(from: 16 * 3600, to: 3600, .notRunning)
        #expect(overnight.text == "Sight wasn't running from yesterday at 6:02\u{202F}PM to 9:02\u{202F}AM.")
        let days = Self.gap(from: 3 * 86400, to: 3600, .switchedOff)
        #expect(days.text == "Network visibility was off from Nov 29 at 10:02\u{202F}AM to 9:02\u{202F}AM.")
        let earlier = Self.gap(from: 26 * 3600, to: 25 * 3600)
        #expect(earlier.text == "Sight may have missed connections from 8:02\u{202F}AM to 9:02\u{202F}AM.")
    }
}
