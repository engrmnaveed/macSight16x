// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// How one key of a destination is found among many. A key that is there and is not found lets through what the person
/// said never to; one found in another's place stops what nobody asked to stop.
@Suite("Key table")
struct KeyTableTests {
    typealias Key = DestinationKeys.Key

    /// Each key can be told from the others by more than its place.
    static func key(_ place: UInt32) -> Key {
        Key(
            place: place,
            exact: place.isMultiple(of: 3) ? .confirmed : nil,
            under: place.isMultiple(of: 2) ? .unconfirmed : .confirmed
        )
    }

    static func isSame(_ one: Key?, _ other: Key?) -> Bool {
        one?.place == other?.place && one?.exact == other?.exact && one?.under == other?.under
    }

    /// Checks that every key is found with what it says, and none of the other places.
    static func check(_ places: Set<UInt32>, absent: some Sequence<UInt32>, _ label: String) {
        let table = KeyTable(places.map(key))
        #expect(table.keys.map(\.place) == places.sorted(), "\(label)")
        let lost = places.filter { !isSame(table.key(at: $0), key($0)) }
        #expect(lost.isEmpty, "\(label): \(lost.count) keys not found")
        let made = absent.filter { !places.contains($0) && table.key(at: $0) != nil }
        #expect(made.isEmpty, "\(label): \(made.count) keys found that are not there")
    }

    /// A few keys, as many as are still searched, one more, a power of two and its neighbors, all the domains of all
    /// the names a flow can have, and more than a slot can number.
    @Test(arguments: [0, 1, 2, KeyTable.few, KeyTable.few + 1, 63, 64, 65, 6096, 65534, 65535, 70000])
    func `every key is found, and no other`(_ count: Int) {
        let near = Set((0 ..< count).map { UInt32($0) * 3 + 1 })
        Self.check(near, absent: 0 ..< UInt32(count) * 3 + 9, "\(count) near each other")
        let far = Set((0 ..< count).map { UInt32.max - UInt32($0) * 7 })
        Self.check(far, absent: far.map { $0 &- 1 } + [0, .max - 1], "\(count) at the end")
    }

    /// Places that all belong in one slot: most of them have to be left out of the slots, and are still found.
    @Test func `keys that share a slot are all found`() {
        let count = 100
        let slot = KeyTable.slot(of: 1, among: KeyTable.slots(for: count))
        let sharing = (1 ... UInt32.max).lazy
            .filter { KeyTable.slot(of: $0, among: KeyTable.slots(for: count)) == slot }
            .prefix(2 * count).map(\.self)
        #expect(sharing.count == 2 * count)
        let there = Set(sharing.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element))
        #expect(there.count == count)
        Self.check(there, absent: sharing, "one slot")
        // The ones around them are not taken for one of theirs either.
        Self.check(there, absent: sharing.flatMap { [$0 - 1, $0 + 1] }, "one slot")
    }

    /// The last slots run over into the first.
    @Test func `keys that share the last slot are all found`() {
        let slots = KeyTable.slots(for: 40)
        let sharing = (1 ... UInt32.max).lazy
            .filter { KeyTable.slot(of: $0, among: slots) >= slots - 2 }
            .prefix(80).map(\.self)
        let there = Set(sharing.prefix(40))
        #expect(there.count == 40)
        Self.check(there, absent: sharing, "last slots")
    }

    @Test func `any set of keys answers as a plain reading of it does`() {
        for seed in FuzzRun(defaultCount: 400).seeds {
            var random = TableRandom(seed: seed)
            let span = random.pick([40, 500, 20000, Int(UInt32.max)])
            let places = Set((0 ..< random.below(400)).map { _ in UInt32(random.below(span)) })
            let others = (0 ..< 200).map { _ in UInt32(random.below(span)) }
            Self.check(places, absent: others, "seed \(seed)")
        }
    }

    @Test func `a place given more than once is one key with the strongest of each match`() {
        let given = [
            Key(place: 9, exact: nil, under: .unconfirmed),
            Key(place: 4, exact: .unconfirmed, under: nil),
            Key(place: 9, exact: .unconfirmed, under: .confirmed),
            Key(place: 4, exact: .confirmed, under: nil),
        ]
        for keys in [given, given.reversed()] {
            let table = KeyTable(keys)
            #expect(table.keys.map(\.place) == [4, 9])
            #expect(Self.isSame(table.key(at: 4), Key(place: 4, exact: .confirmed, under: nil)))
            #expect(Self.isSame(table.key(at: 9), Key(place: 9, exact: .unconfirmed, under: .confirmed)))
        }
    }
}
