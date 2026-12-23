// SPDX-License-Identifier: Apache-2.0

/// What a destination is known by, in the order of the string pool, and the way to one place of it.
///
/// Most flows have a few keys, which a binary search finds. One with many names can have thousands, and each entry of
/// each list is looked up among them, so those get slots: a key stands in the slot its place belongs in or in one of
/// the next few. Where all of those are taken it is left out of the slots, and the binary search finds it. So a lookup
/// has a bound whatever the places are.
struct KeyTable {
    typealias Key = DestinationKeys.Key

    /// The most keys that are only searched. For so few the slots cost more to fill than they save.
    static let few = 32

    /// How many slots one key may stand in.
    private static let reach = 8

    /// The keys, each place once, with the strongest match it has.
    let keys: [Key]

    /// The number of the key in each slot, counted from 1; 0 in a free one. Empty where the keys are only searched.
    private let slots: [UInt16]

    /// The most entries of a list that are looked up among the keys. In a longer list it is quicker to look up the
    /// keys among the entries.
    var mostEntries: Int {
        slots.isEmpty ? keys.count : keys.count * 8
    }

    /// Takes keys in any order.
    init(_ keys: [Key]) {
        let merged = Self.merged(keys)
        self.keys = merged
        guard merged.count > Self.few, merged.count <= UInt16.max else {
            slots = []
            return
        }
        var slots = [UInt16](repeating: 0, count: Self.slots(for: merged.count))
        for (number, key) in merged.enumerated() {
            let first = Self.slot(of: key.place, among: slots.count)
            for step in 0 ..< Self.reach {
                let slot = (first + step) & (slots.count - 1)
                if slots[slot] == 0 {
                    slots[slot] = UInt16(number + 1)
                    break
                }
            }
        }
        self.slots = slots
    }

    /// The key at a place of the pool, if the destination has one.
    func key(at place: UInt32) -> Key? {
        if !slots.isEmpty {
            let first = Self.slot(of: place, among: slots.count)
            for step in 0 ..< Self.reach {
                let number = Int(slots[(first + step) & (slots.count - 1)])
                // A key would have been put in a free slot, had it come this far.
                guard number > 0 else { return nil }
                if keys[number - 1].place == place {
                    return keys[number - 1]
                }
            }
        }
        let found = TableSearch.first(in: 0 ..< keys.count) { keys[$0].place < place }
        return found < keys.count && keys[found].place == place ? keys[found] : nil
    }

    /// How many slots there are for so many keys: a power of two, at least twice the keys.
    static func slots(for count: Int) -> Int {
        1 << (Int.bitWidth - max(count * 2 - 1, 1).leadingZeroBitCount)
    }

    /// The slot a place belongs in. Names that are next to each other in the pool are spread over all of them.
    static func slot(of place: UInt32, among slots: Int) -> Int {
        Int((place &* 0x9E37_79B1) >> (32 - UInt32(slots.trailingZeroBitCount)))
    }

    private static func merged(_ keys: [Key]) -> [Key] {
        var merged: [Key] = []
        merged.reserveCapacity(keys.count)
        for key in keys.sorted(by: { $0.place < $1.place }) {
            guard let last = merged.last, last.place == key.place else {
                merged.append(key)
                continue
            }
            merged[merged.count - 1].exact = strongest(last.exact, key.exact)
            merged[merged.count - 1].under = strongest(last.under, key.under)
        }
        return merged
    }

    private static func strongest(_ one: MatchBasis?, _ other: MatchBasis?) -> MatchBasis? {
        guard let one, let other else { return one ?? other }
        return max(one, other)
    }
}
