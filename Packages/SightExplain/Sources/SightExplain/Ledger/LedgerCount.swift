// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What one connection's records say it carried in the day, and how far to trust it: the one rule for it, by which the
/// day's ledger (`LedgerConnection`) and the Agents list's totals (`FollowedConnection`) both count.
///
/// A provider counts a connection from its start, so what a connection that was open when the day began carried in the
/// day is what its count grew by since the day's first record of it.
struct LedgerCount: Sendable, Equatable {
    /// When the day began.
    private let start: Date
    /// Whether the connection was first seen before the day began.
    private let wasOpenBefore: Bool
    /// Whether nothing it carried in the day before its first record can be missing: its start was seen, or lay before
    /// the day.
    private let startIsCovered: Bool
    /// Whether its end was seen, or it has none so far. One known only by a look may have carried more.
    private var endIsCovered = true
    /// The last count any record gave.
    private var last: ByteCounts?
    /// Why the latest record gives no count, or `nil` when it gives one.
    private var missing: UnknownReason?
    /// Whether every count came from a provider that counts everything (`Coverage.exact`).
    private var isExact = true
    /// The last count given by the day's start, and the first given from then on.
    private var before: ByteCounts?
    private var from: ByteCounts?

    /// Counts a connection from its first record, for a day that began at `start`.
    init(_ record: ConnectionActivity, start: Date) {
        self.start = start
        wasOpenBefore = record.firstSeen < start
        startIsCovered = record.firstSeen < start || record.firstSeenIsStart
        note(record)
    }

    /// Takes in the count a later record gives.
    mutating func note(_ record: ConnectionActivity) {
        endIsCovered = record.end?.isExact ?? true
        switch Self.given(by: record) {
        case let .known(count):
            last = count
            missing = nil
            isExact = isExact && record.coverage.bytes == .exact
            if record.latestActivity <= start {
                before = count
            }
            if record.latestActivity >= start, from == nil {
                from = count
            }
        case let .unknown(reason):
            missing = reason
        }
    }

    /// The count a record gives, or why it gives none. One worked out from other facts may be wrong either way, so it
    /// is no count, not even a least one.
    static func given(by record: ConnectionActivity) -> Observed<ByteCounts> {
        record.coverage.bytes == .inferred ? .unknown(.notReported) : record.bytes
    }

    /// What it carried in the day. What a gap can have hidden is the whole day's to say (`CoveredTime`).
    var bytes: LedgerBytes {
        LedgerBytes(sent: amount(\.sent), received: amount(\.received))
    }

    private func amount(_ side: KeyPath<ByteCounts, UInt64>) -> LedgerAmount {
        guard let last = last?[keyPath: side] else { return .notKnown(missing ?? .notReported) }
        var number = last
        var isWhole = startIsCovered && endIsCovered && isExact && missing == nil
        if wasOpenBefore {
            guard let from = from?[keyPath: side] else { return .notKnown(missing ?? .notReported) }
            // The count at the day's start lies between the two records around it, so it is known when they agree. A
            // count that went back says nothing.
            isWhole = isWhole && before?[keyPath: side] == from && last >= from
            number = last >= from ? last - from : 0
        }
        if isWhole {
            return .exact(number)
        }
        return number > 0 ? .atLeast(number) : .notKnown(missing ?? .notReported)
    }
}
