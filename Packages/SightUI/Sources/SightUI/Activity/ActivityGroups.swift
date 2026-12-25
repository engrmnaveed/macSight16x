// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One group of the timeline under its header (B3: `.grp`; the lead's ruling D9 on M2-11).
struct ActivityGroup: Hashable, Identifiable {
    /// What the header says.
    enum Title: Hashable {
        /// The last 10 minutes: "Just now".
        case justNow
        /// The rest of today: "Earlier today".
        case earlierToday
        /// A day before today, named as the formatter names it: "Yesterday", "Dec 9".
        case day(Date)
        /// An hour of a day of more than `ActivityHours.linesAbove` lines: "10:00 AM to now", "9:00 AM to 10:00 AM",
        /// and "Yesterday, 9:00 PM to 10:00 PM" on another day. `end` is `nil` for the hour that holds now.
        case hour(start: Date, end: Date?, day: Date?)
    }

    /// Which group it is while the timeline is shown. An hour stays the same one when it has passed, though its title
    /// is another then.
    enum Key: Hashable {
        case justNow
        case earlierToday
        case day(Date)
        case hour(Date)
    }

    let title: Title

    /// The entries under the header, newest first.
    let entries: [ActivityEntry]

    /// The programs of an hour's lines, in words, which its header says while the hour is closed.
    var programs: ActivityCellText?

    var id: Key {
        switch title {
        case .justNow: .justNow
        case .earlierToday: .earlierToday
        case let .day(day): .day(day)
        case let .hour(start, _, _): .hour(start)
        }
    }

    /// The hour's first moment, or `nil` for a group that is not an hour.
    var hour: Date? {
        if case let .hour(start, _, _) = title {
            return start
        }
        return nil
    }

    /// Whether it is the hour that holds now.
    var isPresentHour: Bool {
        if case .hour(_, nil, _) = title {
            return true
        }
        return false
    }

    /// How many of its lines tell of what is connected now.
    var goingOnCount: Int {
        entries.count { $0.line?.isGoingOn == true }
    }

    /// Whether the header shows its count as well as reading it (F2, Very much: an hour's header does).
    var showsCount: Bool {
        hour != nil
    }

    /// Whether the header closes the group: an hour with a line that a closed hour does not show.
    var folds: Bool {
        hour != nil && entries.contains { !$0.staysInSight }
    }

    /// The entries drawn under the header: all of them, or in a closed hour those that stay in sight.
    func shown(isOpen: Bool) -> [ActivityEntry] {
        isOpen || !folds ? entries : entries.filter(\.staysInSight)
    }

    /// The header's words.
    func heading(now: Date, formatter: SightFormatter) -> String {
        switch title {
        case .justNow:
            ActivityText.justNow
        case .earlierToday:
            ActivityText.earlierToday
        case let .day(day):
            formatter.day(day, now: now)
        case let .hour(start, end, day):
            ActivityText.hour(
                from: formatter.clockTime(start),
                to: end.map(formatter.clockTime),
                day: day.map { formatter.day($0, now: now) }
            )
        }
    }

    /// How many lines the group holds. A gap is not counted: it is not an event, and the chips count lines alone.
    var lineCount: Int {
        entries.count(where: \.isLine)
    }

    /// The count the header shows and reads: "12 events", its lines alone.
    func count(formatter: SightFormatter) -> String {
        let lines = lineCount
        return ActivityText.events(formatter.count(lines), isOne: lines == 1)
    }
}

/// How the timeline's entries fall into groups (the lead's ruling D9 on M2-11): by day, today split into "Just now",
/// the last 10 minutes, and "Earlier today"; a day of more than 200 lines is split into its hours instead, and stays
/// so while the page is shown (`ActivityDayForms`). Lines are counted as the headers and the chips count them: a gap
/// is not one.
enum ActivityGroups {
    /// How long "Just now" lasts: 10 minutes (ruling D9, a proposal for the owner).
    static let justNow: TimeInterval = 10 * 60

    /// The groups of entries given newest first, seen from `now`, in the formatter's calendar. An entry dated after
    /// now (a clock a little ahead) is today's, and just now. `programs` are those of each hour's lines, in words, by
    /// the hour's first moment, and `forms` the days' forms as they were chosen when the page was shown.
    static func make(
        _ entries: [ActivityEntry],
        now: Date,
        calendar: Calendar,
        programs: [Date: ActivityCellText] = [:],
        forms: ActivityDayForms = ActivityDayForms()
    ) -> [ActivityGroup] {
        let today = calendar.startOfDay(for: now)
        var days: [(day: Date, entries: [ActivityEntry])] = []
        for entry in entries {
            let day = min(calendar.startOfDay(for: entry.time), today)
            if days.last?.day == day {
                days[days.count - 1].entries.append(entry)
            } else {
                days.append((day, [entry]))
            }
        }
        return days.flatMap { day, entries in
            if forms.isByHour(day, lines: entries.count(where: \.isLine)) {
                return hours(entries, now: now, calendar: calendar).map { hour, entries in
                    let isPresent = day == today && now < hour.end
                    return ActivityGroup(
                        title: .hour(
                            start: hour.start, end: isPresent ? nil : hour.end, day: day == today ? nil : day
                        ),
                        entries: entries,
                        programs: programs[hour.start]
                    )
                }
            }
            guard day == today else {
                return [ActivityGroup(title: .day(day), entries: entries)]
            }
            let recent = now.addingTimeInterval(-justNow)
            let split = entries.firstIndex { $0.time < recent } ?? entries.endIndex
            return [
                ActivityGroup(title: .justNow, entries: Array(entries[..<split])),
                ActivityGroup(title: .earlierToday, entries: Array(entries[split...])),
            ].filter { !$0.entries.isEmpty }
        }
    }

    /// A day's entries by the hour of the clock they stand in, the newest first.
    private static func hours(
        _ entries: [ActivityEntry],
        now: Date,
        calendar: Calendar
    ) -> [(hour: DateInterval, entries: [ActivityEntry])] {
        var hours: [(hour: DateInterval, entries: [ActivityEntry])] = []
        for entry in entries {
            let hour = ActivityHours.hour(of: entry.time, now: now, calendar: calendar)
            if hours.last?.hour.start == hour.start {
                hours[hours.count - 1].entries.append(entry)
            } else {
                hours.append((hour, [entry]))
            }
        }
        return hours
    }
}
