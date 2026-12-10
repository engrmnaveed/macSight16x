// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Bursts by the time something is due for them, earliest first.
///
/// An entry can go stale, when its burst is sealed or its time moves. The grouper checks each entry it takes against
/// the burst, and rebuilds the queue from the bursts when stale entries outnumber live ones, so that it stays within a
/// few entries for each open burst.
typealias DeadlineQueue = Heap<DeadlineEntry>

/// A burst and the time something is due for it, ordered by time and then by burst: a total order.
struct DeadlineEntry: HeapEntry, Equatable {
    let time: Date
    let burst: BurstID

    func comesBefore(_ other: DeadlineEntry) -> Bool {
        time < other.time || (time == other.time && burst < other.burst)
    }
}

/// What a `Heap` holds: entries in a total order, so that the same entries always come out in the same order.
protocol HeapEntry: Sendable {
    func comesBefore(_ other: Self) -> Bool
}

/// A binary min-heap: the entry that comes first is at the top.
struct Heap<Entry: HeapEntry>: Sendable {
    private(set) var entries: [Entry] = []

    var count: Int {
        entries.count
    }

    var first: Entry? {
        entries.first
    }

    mutating func push(_ entry: Entry) {
        entries.append(entry)
        var child = entries.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard entries[child].comesBefore(entries[parent]) else { break }
            entries.swapAt(child, parent)
            child = parent
        }
    }

    @discardableResult
    mutating func popFirst() -> Entry? {
        guard let first = entries.first else { return nil }
        let last = entries.removeLast()
        guard !entries.isEmpty else { return first }
        entries[0] = last
        var parent = 0
        while true {
            let left = 2 * parent + 1
            let right = left + 1
            var smallest = parent
            if left < entries.count, entries[left].comesBefore(entries[smallest]) {
                smallest = left
            }
            if right < entries.count, entries[right].comesBefore(entries[smallest]) {
                smallest = right
            }
            guard smallest != parent else { break }
            entries.swapAt(parent, smallest)
            parent = smallest
        }
        return first
    }

    /// Replaces every entry. Entries in order are a valid heap.
    mutating func rebuild(_ newEntries: [Entry]) {
        entries = newEntries.sorted { $0.comesBefore($1) }
    }

    mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
    }
}
