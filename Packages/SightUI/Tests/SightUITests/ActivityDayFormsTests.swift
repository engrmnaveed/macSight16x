// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// A day is told by hour or not as it was chosen when the page was shown, however many lines it comes to have while
/// the page is (views.md §13.8). When the feed chooses is `ActivityHourFeedTests`' in `SightPresentation`.
struct ActivityDayFormsTests {
    typealias State = ActivityStateTests

    private static let now = State.now
    private static let calendar = State.formatter.calendar

    /// `count` lines half a minute apart, the newest `ago` seconds before now.
    private static func lines(
        _ count: Int, ago: TimeInterval = 0, _ notice: ActivityLine.Notice? = nil
    ) -> [ActivityLine] {
        (0 ..< count).map { place in
            State.line(UInt64(ago) + UInt64(count - place), secondsAgo: ago + Double(place) * 30, notice)
        }
    }

    /// The forms chosen for a page of these lines, each day's by what was chosen before where something was.
    private static func forms(
        _ lines: [ActivityLine], after chosen: ActivityDayForms = ActivityDayForms()
    ) -> ActivityDayForms {
        var forms = chosen
        forms.choose(for: lines.map(\.time), now: now, calendar: calendar)
        return forms
    }

    private static func timeline(_ lines: [ActivityLine], _ forms: ActivityDayForms) -> ActivityTimeline {
        ActivityTimeline(lines: lines, now: now, depth: .glance, forms: forms)
    }

    /// One line fewer, or one more, changes nothing while the page is shown; shown again, the day goes by its lines.
    @Test(arguments: [(201, 200), (201, 1), (201, 900), (200, 201), (1, 900)])
    func `a day stays as it was told when the page was shown`(shown: Int, later: Int) {
        let forms = Self.forms(Self.lines(shown))
        let lines = Self.lines(later)
        let after = Self.forms(lines, after: forms)
        #expect(after == forms)
        let groups = Self.timeline(lines, after).groups(.all, calendar: Self.calendar)
        #expect(groups.allSatisfy { ($0.hour != nil) == (shown > 200) })
        // Whoever names an hour's programs goes by the same form.
        let starts = ActivityHours.starts(of: lines.map(\.time), now: Self.now, calendar: Self.calendar, forms: after)
        #expect(starts == groups.flatMap { group in group.entries.map { _ in group.hour } })
        let again = Self.timeline(lines, Self.forms(lines)).groups(.all, calendar: Self.calendar)
        #expect(again.allSatisfy { ($0.hour != nil) == (later > 200) })
    }

    /// Midnight passes while the page is shown. The day before stays as it was, and the new one, which begins with a
    /// line or two, is told as they are.
    @Test func `a day that begins while the page is shown has a form of its own`() {
        // It is 10:02, so the newest of these is of 9 PM the day before.
        let before = Self.lines(201, ago: 13 * 3600)
        let chosen = Self.forms(before)
        let first = Self.forms(Self.lines(2) + before, after: chosen)
        #expect(first != chosen)
        let lines = Self.lines(201) + before.dropLast()
        let groups = Self.timeline(lines, Self.forms(lines, after: first)).groups(.all, calendar: Self.calendar)
        #expect(groups.map { $0.heading(now: Self.now, formatter: State.formatter) } == [
            "Just now", "Earlier today",
            "Yesterday, 9:00\u{202F}PM to 10:00\u{202F}PM", "Yesterday, 8:00\u{202F}PM to 9:00\u{202F}PM",
            "Yesterday, 7:00\u{202F}PM to 8:00\u{202F}PM",
        ])
        let again = Self.timeline(lines, Self.forms(lines)).groups(.all, calendar: Self.calendar)
        #expect(again.map { $0.heading(now: Self.now, formatter: State.formatter) } == [
            "10:00\u{202F}AM to now", "9:00\u{202F}AM to 10:00\u{202F}AM", "8:00\u{202F}AM to 9:00\u{202F}AM",
            "Yesterday",
        ])
    }

    /// A chip that filters goes by the lines it keeps, whatever All was chosen, and All is as it was when a person
    /// comes back to it.
    @Test func `a chip that filters goes by its own lines`() {
        let lines = Self.lines(195) + Self.lines(6, ago: 6000, .new)
        let forms = Self.forms(lines)
        let timeline = Self.timeline(Array(lines.dropFirst()), forms)
        #expect(timeline.groups(.new, calendar: Self.calendar).map(\.title) == [.earlierToday])
        #expect(timeline.groups(.all, calendar: Self.calendar).allSatisfy { $0.hour != nil })
    }

    /// What is drawn goes by it too: the rows of the present hour, and the headers of the hours before.
    @MainActor
    @Test func `the timeline draws a day in the form chosen`() {
        let timeline = Self.timeline(Self.lines(200), Self.forms(Self.lines(201)))
        let rects = WindowCheck.rects(
            of: ActivityTimelineView(timeline).environment(\.activityTimelineScrolls, false)
        )
        #expect(rects.keys.count { $0.hasPrefix("row.") && $0.hasSuffix(".line") } == 5, "from 10:00 on")
    }
}
