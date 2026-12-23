// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

/// One of the things a ledger lists up to a limit: a user, a host, an address and port, or a gap.
protocol LedgerListed: Sendable {
    associatedtype Key: Comparable & Sendable

    /// What tells it apart, and what decides whether it is listed. Never how a name displays.
    var key: Key { get }

    /// How many connections it stands for, or how many times it was given.
    var count: Int { get }

    /// Adds what another part of the day says of the same thing.
    mutating func merge(_ other: Self)
}

/// Things listed up to a limit, each with how much it stands for: the first by key, whatever order they came in, and a
/// count of the rest.
///
/// It is only ever added to. So a key that was left out once has as many smaller keys as the limit for good and is
/// never listed again, and nothing is counted twice or lost: the result is the same for any order of the same parts.
struct LedgerNames<Item: LedgerListed>: Sendable {
    let limit: Int

    /// What is listed, by key.
    private(set) var items: [Item] = []

    /// How much the things that are not listed stand for: a count of connections, not of things, since telling those
    /// apart would let the list grow without bound.
    private(set) var leftOut = 0

    mutating func add(_ item: Item) {
        let place = items.firstIndex(from: item.key, by: \.key)
        if place < items.count, items[place].key == item.key {
            items[place].merge(item)
        } else if place < limit {
            items.insert(item, at: place)
            if items.count > limit {
                leftOut += items.removeLast().count
            }
        } else {
            leftOut += item.count
        }
    }

    mutating func merge(_ other: LedgerNames) {
        for item in other.items {
            add(item)
        }
        leftOut += other.leftOut
    }
}

extension Array {
    /// The place of the first element whose key is not before `key`, in an array sorted by key.
    func firstIndex<Key: Comparable>(from key: Key, by path: KeyPath<Element, Key>) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle][keyPath: path] < key {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}

/// Bytes that order things the same way every time.
struct LedgerOrder: Comparable, Sendable {
    let bytes: [UInt8]

    static func < (one: LedgerOrder, two: LedgerOrder) -> Bool {
        one.bytes.lexicographicallyPrecedes(two.bytes)
    }
}

extension LedgerOrder: PlaceholderPrinting {
    /// A fixed placeholder: the bytes are a name's, a host's or an address's.
    static let placeholder = "<ledger order>"
}

/// When a connection was first seen, and which it was: what decides which of two connections came first, the same way
/// every time.
struct LedgerSighting: Comparable, Sendable {
    let time: Date
    let connection: ConnectionID

    static func < (one: LedgerSighting, two: LedgerSighting) -> Bool {
        (one.time, one.connection.rawValue) < (two.time, two.connection.rawValue)
    }
}
