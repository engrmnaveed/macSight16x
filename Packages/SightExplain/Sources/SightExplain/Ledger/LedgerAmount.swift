// SPDX-License-Identifier: Apache-2.0

import SightCore

/// An amount of data in one direction, with how far to trust it: exact, at least, or not known.
///
/// It is never a zero that stands for "not known", and never an exact number that a part is missing from. "At least
/// nothing" says nothing, so a sum that is not exact and comes to zero is `notKnown`.
public enum LedgerAmount: Sendable, Hashable {
    /// The whole amount: every connection's count is known in full, as last reported, and no connection can have been
    /// missed.
    case exact(UInt64)

    /// The least it may be: a connection may have been missed, or its count is missing or may leave out some of what it
    /// carried. Never zero.
    case atLeast(UInt64)

    /// No connection has a count that says anything, and why.
    case notKnown(UnknownReason)

    /// The sum of amounts: exact only when every one is, and not known when none is known. The sum of none is not
    /// known. A sum past `UInt64.max` is at least that.
    public static func sum(_ amounts: some Sequence<LedgerAmount>) -> LedgerAmount {
        var tally = LedgerAmountTally()
        for amount in amounts {
            tally.count(amount)
        }
        return tally.value(allLeast: false)
    }
}

/// How much an entry's connections sent and received, each direction with its own exactness.
public struct LedgerBytes: Sendable, Hashable {
    /// What this Mac sent.
    public let sent: LedgerAmount

    /// What this Mac received.
    public let received: LedgerAmount

    /// Makes the two amounts.
    public init(sent: LedgerAmount, received: LedgerAmount) {
        self.sent = sent
        self.received = received
    }

    /// The sum of several entries' amounts, each direction by `LedgerAmount.sum(_:)`: a session's or the day's.
    public init(summing bytes: some Sequence<LedgerBytes>) {
        let all = Array(bytes)
        sent = .sum(all.map(\.sent))
        received = .sum(all.map(\.received))
    }

    /// Both directions together, by `LedgerAmount.sum(_:)`.
    public var total: LedgerAmount {
        .sum([sent, received])
    }
}

/// Amounts as they are added up, in any order: a total that cannot overflow, and how many parts it leaves short.
struct LedgerAmountTally: Sendable {
    /// The sum of every number given. 2^64 parts of at most 2^64 each fit.
    private(set) var total: UInt128 = 0
    /// Whether every part so far was exact.
    private(set) var isExact = true
    /// Whether any part gave a number.
    private(set) var hasNumber = false
    /// The parts that gave none, by why.
    private(set) var unknown = BurstTally.Unknown()

    mutating func count(_ amount: LedgerAmount) {
        switch amount {
        case let .exact(bytes):
            total += UInt128(bytes)
            hasNumber = true
        case let .atLeast(bytes):
            total += UInt128(bytes)
            hasNumber = true
            isExact = false
        case let .notKnown(reason):
            unknown.count(reason, 1)
            isExact = false
        }
    }

    /// Adds the parts another tally added up.
    mutating func merge(_ other: LedgerAmountTally) {
        total += other.total
        isExact = isExact && other.isExact
        hasNumber = hasNumber || other.hasNumber
        unknown.count(.notCovered, other.unknown.notCovered)
        unknown.count(.notReported, other.unknown.notReported)
    }

    /// The sum, or, with `allLeast`, the sum when something that is not counted may be missing from it.
    func value(allLeast: Bool) -> LedgerAmount {
        guard hasNumber else { return .notKnown(unknown.reason ?? .notReported) }
        if isExact, !allLeast, let bytes = UInt64(exactly: total) {
            return .exact(bytes)
        }
        return total == 0 ? .notKnown(unknown.reason ?? .notReported) : .atLeast(UInt64(clamping: total))
    }
}
