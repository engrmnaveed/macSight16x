// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What one connection's records say it carried in the day.
///
/// A provider counts a connection from its start, so what a connection that was open when the day began carried in the
/// day is what its count grew by since the day's first record of it.
struct LedgerCount: Sendable {
    /// The last count any record gave.
    private var last: ByteCounts?
    /// Why the latest record gives no count, or `nil` when it gives one.
    private var missing: UnknownReason?
    /// Whether every count came from a provider that counts everything (`Coverage.exact`).
    private var isExact = true
    /// The last count given by the day's start, and the first given from then on.
    private var before: ByteCounts?
    private var from: ByteCounts?

    /// Takes in the count a record gives, for a day that began at `start`.
    mutating func note(_ record: ConnectionActivity, start: Date) {
        // A count worked out from other facts may be wrong either way, so it is no count, not even a least one.
        let given: Observed<ByteCounts> = record.coverage.bytes == .inferred ? .unknown(.notReported) : record.bytes
        switch given {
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

    /// What it carried in the day.
    ///
    /// - Parameters:
    ///   - wasOpenBefore: Whether it was first seen before the day began.
    ///   - sawAll: Whether nothing else says that some of it may be missing: a start that was not seen, a gap in its
    ///     life, an end known only to have come by a look.
    func bytes(wasOpenBefore: Bool, sawAll: Bool) -> LedgerBytes {
        LedgerBytes(
            sent: amount(\.sent, wasOpenBefore: wasOpenBefore, sawAll: sawAll),
            received: amount(\.received, wasOpenBefore: wasOpenBefore, sawAll: sawAll)
        )
    }

    private func amount(_ side: KeyPath<ByteCounts, UInt64>, wasOpenBefore: Bool, sawAll: Bool) -> LedgerAmount {
        guard let last = last?[keyPath: side] else { return .notKnown(missing ?? .notReported) }
        var number = last
        var isWhole = sawAll && isExact && missing == nil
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
