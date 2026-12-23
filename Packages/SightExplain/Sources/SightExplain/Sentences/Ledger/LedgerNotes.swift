// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines under the day's first sentence that say what it leaves out and what Sight may have missed, so that
/// "nothing listed" never reads as "nothing happened": a line for each gap, then for what the sources cannot see, then
/// for the browsers and for another account.
///
/// Two things have no line: that whose a connection was had to be worked out, and that names were missing in a part of
/// the day alone, where "Names are not available" would not be true of the rest.
enum LedgerNotes {
    /// The most gaps that get a line each. More are counted in one line.
    static let gapLines = 3

    /// The lines of a day. `isSampled` says that a source that looks at intervals gave a day with no connection, which
    /// says nothing of its source itself.
    static func lines(_ day: LedgerDay, isSampled: Bool, _ context: SentenceContext) -> [String] {
        let coverage = day.coverage
        var lines = gaps(day, context.formatter)
        if isSampled || coverage.existence.contains(.sampled) {
            lines.append(coverage.longestInterval.map {
                LedgerSummaryKey.shortMissed.text(context.formatter.duration($0))
            } ?? LedgerSummaryKey.shortMissedAtIntervals.text())
        }
        if coverage.notFollowed > 0 {
            lines.append(LedgerSummaryKey.notFollowed.text())
        }
        if coverage.names == [.unavailable] {
            lines.append(InspectorKey.namesNotCoveredWhy.text())
        }
        if day.entries.contains(where: \.isBrowsers) {
            lines.append(LedgerSummaryKey.browsersNotCounted.text())
        }
        if day.hasAnotherAccounts {
            lines.append(LedgerSummaryKey.anotherAccountsNotCounted.text())
        }
        return lines
    }

    /// A line for each gap in which something may have been missed, in time order, or one line for all when there are
    /// more than `gapLines`.
    private static func gaps(_ day: LedgerDay, _ formatter: SightFormatter) -> [String] {
        let gaps = day.coverage.gaps.filter(\.reason.mayHaveMissed)
        let count = gaps.count + day.coverage.gapsLeftOut
        guard count > gapLines || day.coverage.gapsLeftOut > 0 else {
            return gaps.map { line($0, since: day.start, formatter) }
        }
        return [LedgerSummaryKey.manyGaps.text(formatter.count(count))]
    }

    /// The line of one gap, from the day's start when it began before it. One that begins and ends in the same minute
    /// says about when it was.
    private static func line(_ gap: ObservationGap, since start: Date, _ formatter: SightFormatter) -> String {
        let from = formatter.clockTime(max(gap.from, start))
        let to = formatter.clockTime(gap.to)
        guard from != to else { return LedgerSummaryKey.gapAround.text(from) }
        return (gap.reason == .notRunning ? LedgerSummaryKey.gapNotRunning : .gap).text(from, to)
    }
}
