// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines under the day's first sentence that say what it leaves out and what Sight may have missed, so that
/// "nothing listed" never reads as "nothing happened": first that the person erased what was before, then a line for
/// each time of the day in which something may have been missed, then through when the connections were read if that is
/// not up to now, then for what the sources cannot see, then for the places that are not kept and for another account.
///
/// Two things have no line: that whose a connection was had to be worked out, and that names were missing in a part of
/// the day alone, where "Names are not available" would not be true of the rest.
enum LedgerNotes {
    /// The most times of the day that get a line each. More are counted in one line.
    static let timeLines = 3

    /// The lines of a day. `isSampled` says that a source that looks at intervals gave a day with no connection, which
    /// says nothing of its source itself. `erased` is when the person erased the activity, on a day that began then.
    static func lines(
        _ day: LedgerDay,
        isSampled: Bool,
        erased: String?,
        _ context: SentenceContext
    ) -> [String] {
        let coverage = day.coverage
        var lines = erased.map { [LedgerSummaryKey.erased.text($0)] } ?? []
        lines += times(day, context.formatter)
        if let behind = behind(day, context.formatter) {
            lines.append(behind)
        }
        if let looking = looking(coverage, isSampled: isSampled, context.formatter) {
            lines.append(looking)
        }
        if coverage.notFollowed > 0 {
            lines.append(LedgerSummaryKey.notFollowed.text())
        }
        if coverage.names == [.unavailable] {
            lines.append(InspectorKey.namesNotCoveredWhy.text())
        }
        if let notKept = notKept(day) {
            lines.append(notKept.text())
        }
        if day.hasAnotherAccounts {
            lines.append(LedgerSummaryKey.anotherAccountsNotCounted.text())
        }
        return lines
    }

    /// The line that places which are not kept are not counted, or `nil` for a day with none. It speaks of browsers
    /// only where Sight knows that one connected.
    private static func notKept(_ day: LedgerDay) -> LedgerSummaryKey? {
        let groups = Set(day.entries.map(LedgerGroup.init))
        return switch (groups.contains(.browsers), groups.contains(.notKept)) {
        case (true, true): .browsersAndPlacesNotCounted
        case (true, false): .browsersNotCounted
        case (false, true): .placesNotCounted
        case (false, false): nil
        }
    }

    /// A line for each time in which something may have been missed and that is over, a gap or a stretch seen only at
    /// looks, in time order; or one line for all when there are more than `timeLines`.
    private static func times(_ day: LedgerDay, _ formatter: SightFormatter) -> [String] {
        let coverage = day.coverage
        let gaps = coverage.gaps.filter(\.reason.mayHaveMissed).map { Missed($0) }
        let looks = coverage.looksLeftOut > 0 ? [] : coverage.looks.compactMap { Missed($0) }
        let count = gaps.count + coverage.gapsLeftOut + looks.count
        guard count > timeLines || coverage.gapsLeftOut > 0 else {
            return (gaps + looks)
                .sorted { ($0.from, $0.to) < ($1.from, $1.to) }
                .map { $0.line(since: day.start, formatter) }
        }
        return [LedgerSummaryKey.manyGaps.text(formatter.count(count))]
    }

    /// The line that the connections were read less far than now (`LedgerCoverage.isBehind`), or `nil` when they were
    /// read up to it. It says through when only for a time of this day: of one before it the page says nothing. A
    /// connection made since may have come all the same, so it says no more than that some may not be counted.
    private static func behind(_ day: LedgerDay, _ formatter: SightFormatter) -> String? {
        guard day.coverage.isBehind else { return nil }
        guard case let .known(through) = day.coverage.readThrough, through > day.start else {
            return LedgerSummaryKey.latestNotRead.text()
        }
        return LedgerSummaryKey.readOnlyThrough.text(formatter.clockTime(through))
    }

    /// The line that Sight looks at intervals, or `nil` when nothing says that it does now: a stretch of looks that
    /// goes on, or the source itself on a day with no connection.
    ///
    /// It is said too where when Sight looked is not known: a connection was told of at a look and no stretch was
    /// given, or there were more stretches than the ledger lists.
    private static func looking(
        _ coverage: LedgerCoverage,
        isSampled: Bool,
        _ formatter: SightFormatter
    ) -> String? {
        let goingOn = coverage.looks.filter { $0.to == nil }
        let isUndated = coverage.looksLeftOut > 0
            || coverage.looks.isEmpty && coverage.existence.contains(.sampled)
        guard isSampled || isUndated || !goingOn.isEmpty else { return nil }
        let interval = goingOn.isEmpty ? coverage.longestInterval : goingOn.compactMap(\.interval).max()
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
        case looks(every: Duration?)
    }

    let from: Date
    let to: Date
    private let kind: Kind

    init(_ gap: ObservationGap) {
        (from, to) = (gap.from, gap.to)
        kind = gap.reason == .notRunning ? .notRunning : .gap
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
        case let .looks(interval?):
            return LedgerSummaryKey.looked.text(formatter.duration(interval), first, last)
        case .looks(nil):
            return LedgerSummaryKey.lookedAtIntervals.text(first, last)
        }
    }
}
