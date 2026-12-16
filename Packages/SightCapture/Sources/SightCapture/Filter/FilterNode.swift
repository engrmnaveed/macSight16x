// SPDX-License-Identifier: Apache-2.0

/// A filter's tree. `and` and `or` hold two or more parts each, in the order they were written, and never directly
/// hold a node of their own kind: `a (b c)` is `all([a, b, c])`.
public indirect enum FilterNode: Sendable, Hashable {
    /// One term.
    case term(FilterTerm)
    /// `not`: the part must not match.
    case not(FilterNode)
    /// `and`, written or by adjacency: every part must match.
    case all([FilterNode])
    /// `or`: at least one part must match.
    case any([FilterNode])
}
