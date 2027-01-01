// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines under the day's first sentence that say what it leaves out and what Sight may have missed, so that
/// "nothing listed" never reads as "nothing happened": first that the person erased what was before, then a line for
/// each time of the day in which something may have been missed, then through when the connections were read if that is
/// not up to now, then for what the sources cannot see, then for the places that are not kept and for another account.
///
/// Two things have no line: that whose a connection was had to be worked out, and that names or amounts were missing in
/// a part of the day alone, where that Sight can't see them would not be true of the rest.
enum LedgerNotes {
    /// The most times of the day that get a line each. More are counted in one line.
    static let timeLines = 3

    /// The lines of a day whose first sentence counts so many `places`. `isSampled` says that a source that looks at
    /// intervals gave a day with no connection, which says nothing of its source itself. `erased` is when the person
    /// erased the activity, on a day that began then.
    static func lines(
        _ day: LedgerDay,
        counting places: Int,
        isSampled: Bool,
        erased: String?,
        _ context: SentenceContext
    ) -> [String] {
        let coverage = day.coverage
        var lines = erased.map { [LedgerSummaryKey.erased.text($0)] } ?? []
        lines += times(day, isSampled: isSampled, eachUpTo: timeLines, context.formatter)
        if let behind = Sentence.connectionsBehind(day, context: context) {
            lines.append(behind.body)
        }
        if let looking = looking(coverage, isSampled: isSampled, context.formatter) {
            lines.append(looking)
        }
        if coverage.notFollowed > 0 {
            lines.append(LedgerSummaryKey.notFollowed.text())
        }
        if coverage.hasUnreadable {
            lines.append(LedgerSummaryKey.someUnreadable.text())
        }
        lines += notSeen(names: coverage.hasNoNames, amounts: coverage.hasNoAmounts, counting: places)
        if let notKept = notKept(day) {
            lines.append(notKept.text())
        }
        if day.hasAnotherAccounts {
            lines.append(LedgerSummaryKey.anotherAccountsNotCounted.text())
        }
        return lines
    }

    /// The lines for what no source of a day can know: the names, the amounts. A session's page says them too
    /// (`Sentence.notSeen(_:knowing:)`).
    static func notSeen(names: Bool, amounts: Bool, counting places: Int) -> [String] {
        var lines: [String] = []
        // Said of the addresses counted, so not on a day with none, such as one of a browser's alone.
        if names, places > 0 {
            lines.append(places == 1 ? InspectorKey.namesNotCoveredWhy.text() : LedgerSummaryKey.noNames.text())
        }
        if amounts {
            lines.append(LedgerSummaryKey.noAmounts.text())
        }
        return lines
    }

    /// A deliberate omission is not a failed read. The two rows under "Not kept" have different reasons.
    private static func notKept(_ day: LedgerDay) -> LedgerSummaryKey? {
        let omitted = Set(day.entries.lazy.filter { $0.account == .person && $0.place.isNotKept }.map(\.place.site))
        let browsers = omitted.contains(.browsers)
        if omitted.contains(.notKept) {
            return browsers ? .browsersAndPlacesNotCounted : .placesNotCounted
        }
        if omitted.contains(.webView) {
            return browsers ? .webPagesAndBrowsersNotCounted : .webPagesNotCounted
        }
        return browsers ? .browsersNotCounted : nil
    }

    /// A line for each time in which something may have been missed and that is over, a gap or a stretch seen only at
    /// looks, in time order; or one line that counts them when there are more than `most`. A session's page says them
    /// too, in one line (`Sentence.sessionNotice`).
    static func times(
        _ day: LedgerDay,
        isSampled: Bool,
        eachUpTo most: Int,
        _ formatter: SightFormatter
    ) -> [String] {
        let coverage = day.coverage
        // Overflow counts reports. Without their times we cannot join them or tell which overlapped the session.
        if day.scope.life != nil {
            if coverage.gapsLeftOut > 0 {
                return [LedgerSummaryKey.sessionGapsUncounted.text()]
            }
            if coverage.looksLeftOut > 0 {
                return []
            }
        }
        let gaps = coverage.gaps.filter(\.mayHaveMissed).map { Missed($0) }
        let looks = looksToTell(coverage, isSampled: isSampled).compactMap { Missed($0) }
        let missed = (gaps + looks).sorted { ($0.from, $0.to) < ($1.from, $1.to) }
        let count = missed.count + coverage.gapsLeftOut
        guard count > most || coverage.gapsLeftOut > 0 else {
            return missed.map { $0.line(since: day.start, formatter) }
        }
        let key: LedgerSummaryKey = day.scope.life == nil ? .manyGaps : .sessionGaps
        return [key.text(formatter.count(count))]
    }

    /// The lines of those times alone in which Sight was only at one of its two limits. The activity timeline has a
    /// line among the others for any other gap, and says these over its lines (`TimelineSummary`): the looks went on
    /// through them, so they part none. Where there are too many for a line each, the one line that counts speaks of
    /// the day, so it counts every time of it (`times`), those with a line in the timeline too. `isSampled` says that
    /// the day was seen at looks alone, where its ledger was told of no connection that could say so.
    static func limitTimes(_ day: LedgerDay, isSampled: Bool, _ formatter: SightFormatter) -> [String] {
        let limits = day.coverage.gaps.filter(\.looksWentOn)
        guard limits.count > timeLines else { return limits.map { Missed($0).line(since: day.start, formatter) } }
        return times(day, isSampled: isSampled, eachUpTo: timeLines, formatter)
    }

    /// The stretches seen only at looks that are told with their times: none where there were more than are listed.
    ///
    /// Such a line tells a part of the day from the rest of it. On a day seen at looks alone there is no other part,
    /// and each time Sight ran would have a line of its own to say what the line that it looks at intervals says
    /// already. So while Sight looks, only a stretch that looked less often than it does now, or at intervals not
    /// known, has one.
    private static func looksToTell(_ coverage: LedgerCoverage, isSampled: Bool) -> [LookedOnly] {
        guard coverage.looksLeftOut == 0 else { return [] }
        let isLooksAlone = coverage.existence == [.sampled] || coverage.existence.isEmpty && isSampled
        let goingOn = coverage.looks.filter { $0.to == nil }
        guard isLooksAlone, !goingOn.isEmpty else { return coverage.looks }
        guard let now = goingOn.compactMap(\.interval).max() else { return [] }
        return coverage.looks.filter { stretch in stretch.interval.map { $0 > now } ?? true }
    }

    /// The line that Sight looks at intervals, or `nil` when nothing says that it does now: a stretch of looks that
    /// goes on, or the source itself on a day with no connection.
    ///
    /// It is said too where when Sight looked is not known: a connection was told of at a look and no stretch was
    /// given, or there were more stretches than the ledger lists. A session's page says it as the day's list does
    /// (`Sentence.sessionNotice`).
    static func looking(
        _ coverage: LedgerCoverage,
        isSampled: Bool,
        _ formatter: SightFormatter
    ) -> String? {
        let isUndated = coverage.looksLeftOut > 0
            || coverage.looks.isEmpty && coverage.existence.contains(.sampled)
        return looking(
            goingOn: coverage.looks.filter { $0.to == nil },
            isUndated: isSampled || isUndated,
            longest: coverage.longestInterval,
            formatter
        )
    }

    /// The line that Sight looks at intervals, from the stretches of looks that go on, whether it looks at times not
    /// known, and the longest time between two looks that any connection's source had.
    static func looking(
        goingOn: [LookedOnly],
        isUndated: Bool,
        longest: Duration?,
        _ formatter: SightFormatter
    ) -> String? {
        guard isUndated || !goingOn.isEmpty else { return nil }
        let interval = goingOn.isEmpty ? longest : goingOn.compactMap(\.interval).max()
        return interval.map { LedgerSummaryKey.shortMissed.text(formatter.duration($0)) }
            ?? LedgerSummaryKey.shortMissedAtIntervals.text()
    }
}

/// A time of the day in which something may have been missed, and is over.
private struct Missed {
    /// What made it one.
    private enum Kind {
        case notRunning
        case gap
        case notLooking
        case looks(every: Duration?)
    }

    let from: Date
    let to: Date
    private let kind: Kind

    /// Where the reason is not known, the line claims none, and least that Sight was not running. It then reads as
    /// where Sight ran and had not begun to look.
    init(_ gap: StreamGap) {
        (from, to) = (gap.from, gap.to)
        kind = switch gap.reason {
        case .known(.notRunning): .notRunning
        case .known(.notLooking), .unknown: .notLooking
        case .known: .gap
        }
    }

    /// `nil` for a stretch that goes on.
    init?(_ stretch: LookedOnly) {
        guard let end = stretch.to else { return nil }
        (from, to) = (stretch.from, end)
        kind = .looks(every: stretch.interval)
    }

    /// The line of the time, from the day's start when it began before it. One that begins and ends in the same minute
    /// says about when it was.
    func line(since start: Date, _ formatter: SightFormatter) -> String {
        let first = formatter.clockTime(max(from, start))
        let last = formatter.clockTime(to)
        guard first != last else { return LedgerSummaryKey.gapAround.text(first) }
        switch kind {
        case .notRunning:
            return LedgerSummaryKey.gapNotRunning.text(first, last)
        case .gap:
            return LedgerSummaryKey.gap.text(first, last)
        case .notLooking:
            return LedgerSummaryKey.gapNotLooking.text(first, last)
        case let .looks(interval?):
            return LedgerSummaryKey.looked.text(formatter.duration(interval), first, last)
        case .looks(nil):
            return LedgerSummaryKey.lookedAtIntervals.text(first, last)
        }
    }
}
