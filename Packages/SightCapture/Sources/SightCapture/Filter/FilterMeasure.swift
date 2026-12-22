// SPDX-License-Identifier: Apache-2.0

/// An amount a record has, in bytes or in milliseconds: exact, or only known to lie between bounds. A connection that
/// had already started when it was first seen has carried at least what was counted.
public struct FilterMeasure: Sendable, Hashable {
    /// The least the amount can be.
    public let least: UInt64

    /// The most the amount can be, or `nil` when nothing bounds it. The same as `least` for an exact amount.
    public let most: UInt64?

    /// An amount that is known.
    public init(exactly amount: UInt64) {
        least = amount
        most = amount
    }

    /// An amount of which only a lower bound is known.
    public init(atLeast amount: UInt64) {
        least = amount
        most = nil
    }

    /// An amount between two bounds, both included, or `nil` when `most` is below `least`.
    public init?(from least: UInt64, to most: UInt64) {
        guard least <= most else { return nil }
        self.least = least
        self.most = most
    }

    /// The sum of two amounts. One too large to hold is at least the largest number there is.
    static func + (first: FilterMeasure, second: FilterMeasure) -> FilterMeasure {
        let least = first.least.addingReportingOverflow(second.least)
        guard !least.overflow else { return FilterMeasure(atLeast: .max) }
        guard let firstMost = first.most, let secondMost = second.most else {
            return FilterMeasure(atLeast: least.partialValue)
        }
        let most = firstMost.addingReportingOverflow(secondMost)
        return (most.overflow ? nil : FilterMeasure(from: least.partialValue, to: most.partialValue))
            ?? FilterMeasure(atLeast: least.partialValue)
    }
}

extension FilterRelation {
    /// Whether a value a record has stands in this relation to the one the filter names.
    func holds<Value: Comparable>(_ found: Value, _ named: Value) -> Bool {
        switch self {
        case .equal: found == named
        case .less: found < named
        case .lessOrEqual: found <= named
        case .greater: found > named
        case .greaterOrEqual: found >= named
        }
    }
}

extension FilterComparison<UInt64> {
    /// What the comparison says of an amount: yes or no only when every amount within its bounds gives that answer.
    func answer(for measure: FilterMeasure) -> FilterAnswer {
        let holdsAtLeast = relation.holds(measure.least, value)
        guard relation != .equal else {
            guard measure.least != measure.most else { return FilterAnswer(holdsAtLeast) }
            let isWithin = measure.least <= value && value <= measure.most ?? .max
            return isWithin ? .notKnown : .no
        }
        // The four orders change their answer at most once as the amount grows, so the two ends settle it.
        let isUpward = relation == .greater || relation == .greaterOrEqual
        let holdsAtMost = measure.most.map { relation.holds($0, value) } ?? isUpward
        return holdsAtLeast == holdsAtMost ? FilterAnswer(holdsAtLeast) : .notKnown
    }
}
