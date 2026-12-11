// SPDX-License-Identifier: Apache-2.0

/// An array kept in ascending order, read and changed by binary search.
extension Array where Element: Comparable {
    /// Inserts an element at its place.
    mutating func insertSorted(_ element: Element) {
        insert(element, at: sortedPosition(of: element))
    }

    /// Removes an element, if the array holds it.
    mutating func removeSorted(_ element: Element) {
        let index = sortedPosition(of: element)
        if index < count, self[index] == element {
            remove(at: index)
        }
    }

    /// Whether the array holds an element.
    func containsSorted(_ element: Element) -> Bool {
        let index = sortedPosition(of: element)
        return index < count && self[index] == element
    }

    /// The first place whose element is not before `element`.
    func sortedPosition(of element: Element) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle] < element {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
