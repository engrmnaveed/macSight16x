// SPDX-License-Identifier: Apache-2.0

/// What a table is looked up by beyond its own order, worked out once from it. The table's sections are in order, so
/// most lookups are a binary search and need nothing kept.
struct TableIndex {
    /// The lengths of the blocks the classes hold.
    let classes: BlockLengths

    /// The lengths of the blocks the address entries hold.
    let entries: BlockLengths

    /// Where each list's entries stand.
    let lists: EntryListIndex

    /// Whose rules each rule is.
    let rules: RuleIndex

    init(_ table: DecisionTable) {
        classes = BlockLengths(table.classes.lazy.compactMap { item in
            guard case let .block(block) = item.pattern else { return nil }
            return block
        })
        entries = BlockLengths(table.addressEntries.lazy.map(\.block))
        lists = EntryListIndex(table)
        rules = RuleIndex(table, lists)
    }
}
