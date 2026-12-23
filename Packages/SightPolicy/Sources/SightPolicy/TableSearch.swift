// SPDX-License-Identifier: Apache-2.0

/// Binary search over places that are already in order, as every section of a table is. It allocates nothing.
enum TableSearch {
    /// The first place of `range` that is not before what is looked for, or the end of the range. `isBefore` must be
    /// true for the places before it and false from it on.
    static func first(in range: Range<Int>, notBefore isBefore: (Int) -> Bool) -> Int {
        var low = range.lowerBound
        var high = range.upperBound
        while low < high {
            let middle = low + (high - low) / 2
            if isBefore(middle) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// The same for the places from `start` to `end`, where the one looked for is likely to be close to `start`: it
    /// looks one place on, then two, then four, and searches only the last stretch.
    static func near(_ start: Int, below end: Int, notBefore isBefore: (Int) -> Bool) -> Int {
        var low = start
        var stretch = 1
        while low + stretch - 1 < end, isBefore(low + stretch - 1) {
            low += stretch
            stretch *= 2
        }
        return first(in: low ..< min(low + stretch - 1, end), notBefore: isBefore)
    }
}

extension TableReader.Records {
    /// The place of the record whose order is `key`, in records kept in strictly ascending order, or `nil` if there is
    /// none.
    func place(of key: TableOrder, by order: (Record) -> TableOrder) -> Int? {
        let place = TableSearch.first(in: 0 ..< count) { order(self[$0]) < key }
        return place < count && order(self[place]) == key ? place : nil
    }
}
