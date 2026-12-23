// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Figure {
    /// A number that was counted exactly.
    init(exactly value: Value) {
        self.init(agreeing: .known(value), coverage: .exact)
    }

    /// A number Sight does not have, and why: never a zero.
    init(notKnown reason: UnknownReason) {
        self.init(agreeing: .unknown(reason), coverage: reason == .notCovered ? .unavailable : .exact)
    }
}

extension Figure {
    /// A count or a sum over connections, with the weakest coverage of what was counted and what was missing from it.
    ///
    /// - Parameters:
    ///   - value: What the known parts add up to.
    ///   - hasKnownPart: Whether anything known was counted. With none the number is not known, never zero.
    ///   - missing: Why a part is not known, or `nil` when every part is. A number with a part missing is at least
    ///     `value`, which a figure says as a sampled one.
    ///   - weakest: The weakest coverage of the parts.
    init(counting value: Value, hasKnownPart: Bool = true, missing: UnknownReason? = nil, weakest: Coverage) {
        if !hasKnownPart, let missing {
            self.init(notKnown: missing)
        } else if weakest == .unavailable {
            self.init(notKnown: .notCovered)
        } else if missing != nil, weakest == .exact {
            self.init(agreeing: .known(value), coverage: .sampled)
        } else {
            self.init(agreeing: .known(value), coverage: weakest)
        }
    }

    /// A pair that agrees as it is made here (`Coverage.allows(_:)`), which `init(_:coverage:)` asks of its callers.
    private init(agreeing value: Observed<Value>, coverage: Coverage) {
        self.value = value
        self.coverage = coverage
    }
}

extension Coverage {
    /// The weaker of two coverages: exact, then sampled, then worked out, then none.
    func weaker(_ other: Coverage) -> Coverage {
        weakness >= other.weakness ? self : other
    }

    private var weakness: Int {
        switch self {
        case .exact: 0
        case .sampled: 1
        case .inferred: 2
        case .unavailable: 3
        }
    }
}
