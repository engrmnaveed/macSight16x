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
        /// An hour of a day of more than `ActivityGroups.hourlyAbove` lines: "10:00 AM to now", "9:00 AM to 10:00
        /// AM", and "Yesterday, 9:00 PM to 10:00 PM" on another day. `end` is `nil` for the hour that holds now.
        case hour(start: Date, end: Date?, day: Date?)
    }

    let title: Title

    /// The entries under the header, newest first.
    let entries: [ActivityEntry]

    var id: Title {
        title
    }

    /// Whether the header shows its count as well as reading it (F2, Very much: an hour's header does).
    var showsCount: Bool {
        if case .hour = title {
            return true
        }
        return false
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
/// the last 10 minutes, and "Earlier today"; a day of more than 200 lines is split into its hours instead. Lines are
/// counted as the headers and the chips count them: a gap is not one.
enum ActivityGroups {
    /// How long "Just now" lasts: 10 minutes (ruling D9, a proposal for the owner).
    static let justNow: TimeInterval = 10 * 60

    /// A day with more lines than this is grouped by hour (ruling D9; F2, Very much).
    static let hourlyAbove = 200

    /// The groups of entries given newest first, seen from `now`, in the formatter's calendar. An entry dated after
    /// now (a clock a little ahead) is today's, and just now.
    static func make(_ entries: [ActivityEntry], now: Date, calendar: Calendar) -> [ActivityGroup] {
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
            if entries.count(where: \.isLine) > hourlyAbove {
                return hours(entries, day: day == today ? nil : day, now: now, calendar: calendar)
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

    /// A day's entries by hour; `day` is `nil` for today.
    private static func hours(_ entries: [ActivityEntry], day: Date?, now: Date, calendar: Calendar)
        -> [ActivityGroup]
    {
        var groups: [ActivityGroup] = []
        var start: Date?
        var current: [ActivityEntry] = []
        func close() {
            guard let start, !current.isEmpty else { return }
            let end = calendar.date(byAdding: .hour, value: 1, to: start)
            let isNow = day == nil && end.map { now < $0 } ?? true
            groups.append(ActivityGroup(
                title: .hour(start: start, end: isNow ? nil : end, day: day),
                entries: current
            ))
        }
        for entry in entries {
            let hour = calendar.dateInterval(of: .hour, for: min(entry.time, now))?.start ?? entry.time
            if hour != start {
                close()
                start = hour
                current = []
            }
            current.append(entry)
        }
        close()
        return groups
    }
}
