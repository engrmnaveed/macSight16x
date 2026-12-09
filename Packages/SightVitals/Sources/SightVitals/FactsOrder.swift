// SPDX-License-Identifier: Apache-2.0

import SightCore

// The order the lists of facts are kept in, whatever order the system listed them in, so that the same list read in
// another order is the same facts and consumers get one order (docs/engineering/architecture.md §6.4). Observed text
// is only compared here, never used to build anything.

extension ObservedString {
    /// Whether this text comes before another in a list of facts: in the order of the text, and a whole text before
    /// one that was cut.
    func sortsBefore(_ other: ObservedString) -> Bool {
        guard untrusted == other.untrusted else { return untrusted < other.untrusted }
        return !isTruncated && other.isTruncated
    }
}

extension MetricInstance {
    /// Whether this instance comes before another in a list of facts: one known by index before one known by name,
    /// indexes in the order of their numbers, and names in the order of their text.
    func sortsBefore(_ other: MetricInstance) -> Bool {
        switch (self, other) {
        case let (.index(index), .index(otherIndex)): index < otherIndex
        case (.index, .named): true
        case (.named, .index): false
        case let (.named(name), .named(otherName)): name.sortsBefore(otherName)
        }
    }
}
