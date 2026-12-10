// SPDX-License-Identifier: Apache-2.0

/// The distinct names of a burst's connections (tools, hosts), told apart by a key made of bytes, never by how a name
/// displays.
///
/// The first `limit` keys to come are kept, in the order they came, each with how many connections now in the burst
/// have it. A key is never taken out of the list, so a key that came after the list was full is counted in `leftOut`
/// for as long as a connection has it, and never named. What is shown are the kept names some connection still has.
struct NameTally<Key: Hashable & Sendable, Name: Equatable & Sendable>: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let key: Key
        let name: Name
        var members: Int
    }

    let limit: Int
    private(set) var kept: [Entry] = []
    /// How many connections in the burst have a key that is not kept: a count of connections, not of distinct names,
    /// since keeping the names left out would let a burst's names grow without bound (the lead's ruling W7).
    private(set) var leftOut = 0

    mutating func add(_ key: Key, _ name: Name) {
        if let index = kept.firstIndex(where: { $0.key == key }) {
            kept[index].members += 1
        } else if kept.count < limit {
            kept.append(Entry(key: key, name: name, members: 1))
        } else {
            leftOut += 1
        }
    }

    mutating func remove(_ key: Key) {
        if let index = kept.firstIndex(where: { $0.key == key }) {
            kept[index].members -= 1
        } else {
            leftOut -= 1
        }
    }

    /// The kept names that a connection in the burst still has, in the order they came.
    var names: [Name] {
        kept.filter { $0.members != 0 }.map(\.name)
    }
}
