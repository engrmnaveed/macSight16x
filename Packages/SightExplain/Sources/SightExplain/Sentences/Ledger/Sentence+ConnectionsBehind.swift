// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Why the figures of a page are the least there may have been while the connections were read less far than now
/// (`CoveredTime.isBehind(readThrough:at:)`): one line, in the same words on every page that has such figures.
///
/// It says through when only for a time of the day the page is of: of one before it the page says nothing. A
/// connection made since may have come all the same, so it says no more than that some may not be counted.
public extension Sentence {
    /// The line of a day's ledger, or of one session's: "Sight has read connections only through 08:00, so any made
    /// since then may not be counted." `nil` when they were read up to the moment the day was asked for.
    static func connectionsBehind(_ day: LedgerDay, context: SentenceContext) -> Sentence? {
        guard day.coverage.isBehind else { return nil }
        return behind(readThrough: day.coverage.readThrough, dayStart: day.start, context)
    }

    /// The same line of the Agents list, whose figures are of one day: the line of each of its sessions' pages. A list
    /// with no figure has it too, since a possible agent is found by a connection and may be missing.
    static func connectionsBehind(_ today: ActorsToday, context: SentenceContext) -> Sentence? {
        guard today.isBehind else { return nil }
        return behind(readThrough: today.readThrough, dayStart: today.dayStart, context)
    }

    /// The Now page's line under its rows and its newest lines of activity: why less may stand there than there is. The
    /// line of its agents (`activeRunsNotice(_:lacks:listsRows:)`), which says how far the connections were read, and
    /// then that Sight only looks now and then (`TimelineCoverage.looking(source:context:)`), in the order a session's
    /// page has them. `nil` where neither is so.
    static func nowNotice(_ agents: Sentence?, looking: Sentence?) -> Sentence? {
        switch (agents, looking) {
        case let (agents?, looking?): Sentence(body: StatusKey.twoSentences.text(agents.body, looking.body))
        case let (only?, nil), let (nil, only?): only
        case (nil, nil): nil
        }
    }

    /// What a day that lists who runs lacks of its connections, in one line, or `nil` for nothing: why none is shown at
    /// all ("Today's connections can't be shown yet. Sight is clearing stored data first."), or else that they were not
    /// read up to now, and that some could not be read.
    static func connectionsLacking(_ day: ListedDay, context: SentenceContext) -> Sentence? {
        let notice = day.closed.map { LedgerNotice($0, formatter: context.formatter) }
        let sentences: [Sentence?] = if let notice {
            [notice.title, notice.detail]
        } else {
            [
                connectionsBehind(day.today, context: context),
                day.today.hasUnreadable ? Sentence(body: LedgerSummaryKey.someUnreadable.text()) : nil,
            ]
        }
        let said = sentences.compactMap { $0?.body }
        guard let first = said.first else { return nil }
        return Sentence(body: said.dropFirst().reduce(first) { StatusKey.twoSentences.text($0, $1) })
    }

    private static func behind(
        readThrough: Observed<Date>,
        dayStart: Date,
        _ context: SentenceContext
    ) -> Sentence {
        guard case let .known(through) = readThrough, through > dayStart else {
            return Sentence(body: LedgerSummaryKey.latestNotRead.text())
        }
        return Sentence(body: LedgerSummaryKey.readOnlyThrough.text(context.formatter.clockTime(through)))
    }
}
