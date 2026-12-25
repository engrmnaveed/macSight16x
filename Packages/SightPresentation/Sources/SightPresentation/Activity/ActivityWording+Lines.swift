// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// A day of many lines at 1× (views.md §12.4, §13.8): the row of the page each shared line is, whatever joins it, and
/// the programs of each hour of a day told by hour.
extension ActivityWording {
    /// A line as the view draws it, and whose it is, which the words of its hour are made of.
    struct ToldLine {
        let line: ActivityLine
        let subject: Subject
    }

    /// The programs of an hour in words, and whose lines they were made of.
    struct HourPrograms {
        let subjects: [Subject]
        let words: ActivityCellText?
    }

    /// The first identity of the row of a shared line. A burst's identity is its serial, a number from 1, and an
    /// event's has the top bit set; a shared line's row has the one below it, so no two rows of a page are the same.
    static let firstSharedRow: UInt64 = 1 << 62

    /// Gives each shared line of a read its row: the one it had, or a new one, which no line had before. A line that is
    /// gone gives its row up.
    func keepRows(of lines: [SharedLine]) {
        var rows: [SharedLine.Key: ActivityLine.Identity] = [:]
        for line in lines {
            if let row = sharedRows[line.key] {
                rows[line.key] = row
            } else {
                rows[line.key] = ActivityLine.Identity(Self.firstSharedRow + sharedRowsGiven)
                sharedRowsGiven += 1
            }
        }
        sharedRows = rows
    }

    /// Chooses how the days of these lines are told: all of them at the first read of a showing, and at a later one
    /// only a day that has begun since. So the page does not change its form while a person reads it.
    func chooseForms(of lines: [ToldLine], at moment: Date, showing: Int) {
        if showing != formsShowing {
            forms = ActivityDayForms()
            formsShowing = showing
        }
        forms.choose(for: lines.map(\.line.time), now: moment, calendar: context.formatter.calendar)
    }

    /// The programs whose lines stand in each hour of a day that is told by hour, by the hour's first moment. An hour
    /// is worded again only when its lines are others'.
    func programs(of lines: [ToldLine], at moment: Date) -> [Date: ActivityCellText] {
        var subjects: [Date: [Subject]] = [:]
        let hours = ActivityHours.starts(
            of: lines.map(\.line.time), now: moment, calendar: context.formatter.calendar, forms: forms
        )
        for (line, hour) in zip(lines, hours) {
            guard let hour else { continue }
            subjects[hour, default: []].append(line.subject)
        }
        hourPrograms = subjects.reduce(into: [:]) { made, hour in
            if let known = hourPrograms[hour.key], known.subjects == hour.value {
                made[hour.key] = known
            } else {
                let words = ConnectionTimeline.programs(of: hour.value, context: context)
                made[hour.key] = HourPrograms(
                    subjects: hour.value, words: words.map { ActivityCellText($0, style: .caption) }
                )
            }
        }
        return hourPrograms.compactMapValues(\.words)
    }
}

extension ActivityWording.ToldLine {
    /// A worded line as the view draws it: its first burst is its identity, what its name calls its subject is its
    /// mark, and its notice what its lead says and the chips filter by. Every line `ConnectionTimeline` makes has a
    /// burst behind it, and the bursts of one line have one subject.
    init?(_ line: ConnectionLine, of part: ActivityWording.Part) {
        guard let first = line.bursts.min(), let burst = part.bursts.first(where: { $0.id == first }) else {
            return nil
        }
        subject = burst.subject
        self.line = ActivityLine(
            id: ActivityLine.Identity(first.serial),
            actor: ActivityLine.Actor(burst.subject.shownKind),
            sentence: line.sentence,
            time: line.time,
            notice: line.notice,
            rowID: part.row,
            isGoingOn: line.isGoingOn,
            addresses: line.addresses.map(ActivityAddresses.init)
        )
    }
}

extension ActivityAddresses {
    /// The addresses of a line, each with its times, for the view to word.
    init(_ addresses: ConnectionAddresses) {
        self.init(
            listed: addresses.listed.map { Address(text: $0.text, first: $0.first, last: $0.last) },
            more: addresses.more?.text
        )
    }
}
