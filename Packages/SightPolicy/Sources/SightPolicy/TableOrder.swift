// SPDX-License-Identifier: Apache-2.0

/// The order records of one section are kept in: up to six words compared in turn. Each kind of record says how its
/// fields fill the words, and both the compiler, which sorts, and the decoder, which checks the order, use that one
/// key. Two records with equal keys are the same record, so a section's keys must be strictly ascending.
struct TableOrder: Comparable {
    var first: UInt64 = 0
    var second: UInt64 = 0
    var third: UInt64 = 0
    var fourth: UInt64 = 0
    var fifth: UInt64 = 0
    var sixth: UInt64 = 0

    static func < (lhs: TableOrder, rhs: TableOrder) -> Bool {
        (lhs.first, lhs.second, lhs.third, lhs.fourth, lhs.fifth, lhs.sixth)
            < (rhs.first, rhs.second, rhs.third, rhs.fourth, rhs.fifth, rhs.sixth)
    }

    /// A signed number as a word that orders the same way: its sign bit flipped.
    static func word(_ value: Int64) -> UInt64 {
        UInt64(bitPattern: value) ^ (1 << 63)
    }

    /// A signed number as a word that orders the same way.
    static func word(_ value: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: value) ^ (1 << 31))
    }

    /// Whether every key is strictly above the one before it.
    static func isStrictlyAscending(_ keys: some Sequence<TableOrder>) -> Bool {
        var previous: TableOrder?
        for key in keys {
            if let previous, !(previous < key) {
                return false
            }
            previous = key
        }
        return true
    }
}
