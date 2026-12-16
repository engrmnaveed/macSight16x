// SPDX-License-Identifier: Apache-2.0

/// How a term compares: equal, or one of the four orders, written right after the key's colon (`sent:>1MB`).
public enum FilterRelation: String, Sendable, Hashable, CaseIterable {
    /// Equal: nothing is written.
    case equal = ""
    /// Less than: `<`.
    case less = "<"
    /// Less than or equal: `<=`.
    case lessOrEqual = "<="
    /// Greater than: `>`.
    case greater = ">"
    /// Greater than or equal: `>=`.
    case greaterOrEqual = ">="
}

/// A relation and the value it compares with.
public struct FilterComparison<Value: Sendable & Hashable>: Sendable, Hashable {
    /// How the value is compared.
    public let relation: FilterRelation

    /// The value compared with.
    public let value: Value

    /// Makes a comparison.
    public init(_ relation: FilterRelation, _ value: Value) {
        self.relation = relation
        self.value = value
    }
}
