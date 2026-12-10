// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A number in a summary, with how well the provider knows what it counts.
///
/// The number is `Observed`: a count Sight could not make is unknown, never zero. The coverage says how far to trust a
/// known one: a count under sampled coverage is a lower bound, which a later template words as "at least".
public struct Figure<Value: Sendable & Equatable>: Sendable, Equatable {
    /// The number, or why Sight has none.
    public let value: Observed<Value>

    /// How well the provider knows what the number counts.
    public let coverage: Coverage

    /// Pairs a fact with its coverage, or refuses a pair that disagrees (`Coverage.allows(_:)`).
    public init(_ value: Observed<Value>, coverage: Coverage) throws(InputRefusal) {
        guard coverage.allows(value) else { throw .factDisagreesWithCoverage }
        self.value = value
        self.coverage = coverage
    }
}
