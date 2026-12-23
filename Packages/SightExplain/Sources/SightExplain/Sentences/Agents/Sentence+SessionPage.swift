// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What stands beside the titles and the lanes of a session's page (B7). Each figure is said as the Agents list says
/// it (`Figure.said`): an exact one as it is, zero included, the least there was with "At least", and one not known
/// not at all.
public extension Sentence {
    /// Beside "Talked to": "14 services, grouped by what they are", "At least 13 services, grouped by what they are",
    /// "3 services and 2 addresses, grouped by what they are". One place alone, or addresses alone, are in one group,
    /// so nothing is said of groups ("1 service"). `nil` when no count is known.
    static func sessionCaption(_ summary: SessionSummary, context: SentenceContext) -> Sentence? {
        guard let places = sessionPlaces(summary, withNew: false, context) else { return nil }
        let (services, addresses) = (summary.services.said?.number ?? 0, summary.addresses.said?.number ?? 0)
        guard services > 0, services + addresses > 1 else { return Sentence(body: places) }
        return Sentence(body: SessionKey.grouped.text(places))
    }

    /// Beside the Network lane: "14 services, 2 new", as the session's row in the Agents list says it. `nil` when no
    /// count is known.
    static func sessionNetwork(_ summary: SessionSummary, context: SentenceContext) -> Sentence? {
        sessionPlaces(summary, withNew: true, context).map { Sentence(body: $0) }
    }

    /// Beside the Commands lane: "212 commands", "1 command". `nil` when the count is not known.
    static func sessionCommands(_ summary: SessionSummary, context: SentenceContext) -> Sentence? {
        counted(summary.commands, one: .command, other: .commands, context)
    }

    /// Beside the Files lane: "1 sensitive read", "3 sensitive reads". `nil` when the count is not known.
    static func sensitiveReads(_ reads: Figure<Int>, context: SentenceContext) -> Sentence? {
        counted(reads, one: .sensitiveRead, other: .sensitiveReads, context)
    }

    /// The time a timeline shows: "9:12 AM to now", or with an `end` where the page stands as it was last read, "9:12
    /// AM to 10:02 AM". A time of another day than `now` says which: "Yesterday at 9:12 AM to now". The end says its
    /// day only when it is not the start's: "Yesterday at 9:12 AM to today at 10:02 AM". `nil` when the formatter
    /// cannot show one of the times, and when the start is after the end or after `now`, as a clock set back can give.
    static func timelineSpan(from start: Date, to end: Date?, now: Date, context: SentenceContext) -> Sentence? {
        guard start <= end ?? now, start <= now else { return nil }
        let formatter = context.formatter
        let calendar = formatter.calendar
        let endsWithStart = end.map { calendar.isDate($0, inSameDayAs: start) } ?? true
        let isToday = calendar.isDate(start, inSameDayAs: now) && endsWithStart
        guard let from = clock(start, day: isToday ? nil : .standalone, now: now, formatter) else { return nil }
        guard let end else { return Sentence(body: SessionKey.toNow.text(from)) }
        return clock(end, day: endsWithStart ? nil : .middleOfSentence, now: now, formatter)
            .map { Sentence(body: SessionKey.toTime.text(from, $0)) }
    }

    /// In place of the Commands lane where commands could not be watched: "Commands aren't being watched."
    static var commandsNotWatched: Sentence {
        Sentence(body: SessionKey.commandsNotWatched.text())
    }

    /// In place of the Network lane where connections could not be watched: "Connections aren't being watched."
    static var connectionsNotWatched: Sentence {
        Sentence(body: SessionKey.connectionsNotWatched.text())
    }

    /// In place of the Files lane where files are not watched: "Sight isn't watching files."
    static var filesNotWatched: Sentence {
        Sentence(body: SessionKey.filesNotWatched.text())
    }
}

private extension Sentence {
    /// Where the session connected, in the Agents list's own words.
    static func sessionPlaces(_ summary: SessionSummary, withNew: Bool, _ context: SentenceContext) -> String? {
        summary.totals.flatMap { placesPart($0, withNew: withNew, leading: true, context.formatter) }
    }

    static func counted(
        _ count: Figure<Int>,
        one: SessionKey,
        other: SessionKey,
        _ context: SentenceContext
    ) -> Sentence? {
        count.said.map { count in
            let text = Plural.key(for: count.number, one: one, other: other).text(context.formatter.count(count.number))
            return Sentence(body: part(text, isWhole: count.isWhole, leading: true))
        }
    }

    /// "9:12 AM", or with its day where one is asked for: "Yesterday at 9:12 AM", "Dec 9 at 9:12 AM".
    static func clock(
        _ date: Date,
        day: FormatStyleCapitalizationContext?,
        now: Date,
        _ formatter: SightFormatter
    ) -> String? {
        let clock = formatter.clockTime(date)
        guard clock != SightFormatter.placeholder else { return nil }
        guard let day else { return clock }
        let name = formatter.day(date, now: now, context: day)
        return name == SightFormatter.placeholder ? nil : WhenPhrase.dayAtTime.text(name, clock)
    }
}

private extension SessionSummary {
    /// The places it counts as the Agents list's totals. What those refuse a summary refuses too, so there always are
    /// some.
    var totals: ServiceTotals? {
        try? ServiceTotals(
            services: services,
            newServices: newServices,
            addresses: addresses,
            connections: connections,
            sent: sent
        )
    }
}
