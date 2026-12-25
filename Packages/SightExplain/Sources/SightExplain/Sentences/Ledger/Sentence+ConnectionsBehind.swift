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

    /// The Now page's line under its rows and its newest lines of activity: why less may stand there than there is. How
    /// far the connections were read, and then that Sight only looks now and then
    /// (`TimelineCoverage.looking(source:context:)`), in the order a session's page has them. `nil` where neither is
    /// so.
    static func nowNotice(_ today: ActorsToday, looking: Sentence?, context: SentenceContext) -> Sentence? {
        switch (connectionsBehind(today, context: context), looking) {
        case let (behind?, looking?): Sentence(body: StatusKey.twoSentences.text(behind.body, looking.body))
        case let (only?, nil), let (nil, only?): only
        case (nil, nil): nil
        }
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
