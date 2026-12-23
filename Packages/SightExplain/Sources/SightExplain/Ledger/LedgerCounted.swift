// SPDX-License-Identifier: Apache-2.0

/// How many connections or places a ledger counted: all there were, or the least there may have been.
public enum LedgerCounted: Sendable, Hashable {
    /// Every one: none can have been missed.
    case exact(Int)

    /// Those Sight saw, or could tell apart. There may have been more.
    case atLeast(Int)

    /// The number, whichever it is.
    public var number: Int {
        switch self {
        case let .exact(number), let .atLeast(number): number
        }
    }

    /// Whether it is every one.
    public var isExact: Bool {
        switch self {
        case .exact: true
        case .atLeast: false
        }
    }

    init(_ number: Int, isExact: Bool) {
        self = isExact ? .exact(number) : .atLeast(number)
    }
}
