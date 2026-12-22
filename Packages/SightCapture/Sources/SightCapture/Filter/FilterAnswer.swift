// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a filter, or one part of it, says of a record. A record matches only when the whole filter says yes; one it
/// cannot be checked against is counted apart, never taken for either answer (filter-language.md §11).
public enum FilterAnswer: Sendable, Hashable, CaseIterable {
    /// It matches.
    case yes
    /// It does not match.
    case no // swiftlint:disable:this identifier_name
    /// Something the filter asks about is not known for this record, and what is known does not settle it.
    case notKnown

    init(_ holds: Bool) {
        self = holds ? .yes : .no
    }

    /// The answer of `not`: a fact that is not known is no better known the other way round.
    static prefix func ! (answer: FilterAnswer) -> FilterAnswer {
        switch answer {
        case .yes: .no
        case .no: .yes
        case .notKnown: .notKnown
        }
    }

    /// The answer of `or`: yes if either says yes, else not known if either is not known.
    func or(_ other: FilterAnswer) -> FilterAnswer {
        switch (self, other) {
        case (.yes, _), (_, .yes): .yes
        case (.notKnown, _), (_, .notKnown): .notKnown
        case (.no, .no): .no
        }
    }

    /// The answer of `and`: no if either says no, else not known if either is not known.
    func and(_ other: FilterAnswer) -> FilterAnswer {
        !(!self).or(!other)
    }
}

extension Observed {
    /// What a test says of a fact: not known when the fact is not.
    func answer(_ test: (Value) -> FilterAnswer) -> FilterAnswer {
        switch self {
        case let .known(value): test(value)
        case .unknown: .notKnown
        }
    }
}
