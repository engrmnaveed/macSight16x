// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// The pool as a table holds it: one run of bytes and a word for each string, read back by kind, length and bytes
/// without a copy, and never holding a string it has no room for.
@Suite("Table pool")
struct TablePoolTests {
    /// Random strings of every kind and of 1 to 255 bytes, in no order: the pool keeps the order it is given.
    static func strings(seed: UInt64, count: Int) -> [TableString] {
        var random = TableRandom(seed: seed)
        return (0 ..< count).map { _ in
            let length = random.chance(8) ? random.pick([1, 254, 255]) : 1 + random.below(255)
            return TableString(
                kind: random.pick(TableString.Kind.allCases),
                bytes: (0 ..< length).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            )
        }
    }

    @Test func `each string is read back by its kind, its length and its bytes, in the order it was added`() throws {
        for seed in FuzzRun(defaultCount: 20).seeds {
            let strings = Self.strings(seed: seed, count: 500)
            let pool = TablePool(strings)
            // Checked before any place is read, so a pool short of strings fails here and does not trap below.
            try #require(pool.count == strings.count, "seed \(seed)")
            #expect(pool.byteCount == strings.reduce(0) { $0 + 2 + $1.bytes.count }, "seed \(seed)")
            #expect(pool.run == strings.flatMap(\.bytes), "seed \(seed)")
            for (place, string) in strings.enumerated() {
                #expect(pool.kind(place) == string.kind, "seed \(seed), string \(place)")
                #expect(pool.length(place) == string.bytes.count, "seed \(seed), string \(place)")
                #expect(Array(pool.bytes(place)) == string.bytes, "seed \(seed), string \(place)")
            }
        }
    }

    @Test func `a string's bytes are a view of the pool's run, not a copy`() {
        let pool = TablePool(Self.strings(seed: 7, count: 300))
        pool.run.withUnsafeBufferPointer { run in
            guard let first = run.baseAddress else {
                Issue.record("the run has no storage")
                return
            }
            var expected = 0
            for place in 0 ..< pool.count {
                pool.bytes(place).withUnsafeBufferPointer { bytes in
                    // Each string starts where the one before it ended, inside the run's own storage.
                    #expect(bytes.baseAddress == first + expected, "string \(place)")
                    expected += bytes.count
                }
            }
            #expect(expected == run.count)
        }
    }

    /// Swift has no check at compile time for these, so this test, which every run makes, holds them: a kind added
    /// with a code past 7, or a cap raised past what the start's bits reach, would otherwise wrap in the word with no
    /// trap.
    @Test func `every kind's code fits its three bits, and the cap fits the start's bits`() {
        for kind in TableString.Kind.allCases {
            #expect((1 ... 7).contains(kind.rawValue), "\(kind)")
        }
        // The kind's bits sit between the length's byte and the start.
        #expect(TablePool.startShift == 8 + 3)
        // A start is below the cap, and the length's byte and its kind's two bytes come out of the cap too.
        #expect(TableSection.strings.maximumCount <= 1 << (32 - Int(TablePool.startShift)))
    }

    @Test func `a full pool reads its last string`() throws {
        // 4,080 strings of 255 bytes and 1 more of 14: exactly the cap, with each string's kind and length.
        var strings = (0 ..< 4080).map { index in
            TableString(kind: .signingIdentifier, bytes: [UInt8](repeating: UInt8(index % 251), count: 255))
        }
        strings.append(TableString(kind: .serviceKey, bytes: [UInt8](repeating: 0x7A, count: 14)))
        let pool = TablePool(strings)
        #expect(pool.byteCount == TableSection.strings.maximumCount)
        try #require(pool.count == strings.count)
        #expect(pool.kind(4080) == .serviceKey && pool.length(4080) == 14)
        #expect(Array(pool.bytes(4080)) == strings[4080].bytes)
        #expect(Array(pool.bytes(4079)) == strings[4079].bytes)
    }

    @Test func `a string past the cap is not held, and the pool counts as past the cap from then on`() throws {
        var pool = TablePool()
        let full = TableSection.strings.maximumCount / 257
        for index in 0 ..< full {
            pool.append(.team, [UInt8](repeating: UInt8(index % 200), count: 255))
        }
        let room = TableSection.strings.maximumCount - pool.byteCount
        // Checked before the room sizes an array, so a pool that counts wrong fails here and does not trap below.
        try #require(room < 257 && room > 3)
        // One byte more than the room is not held; a string that would fit is not held after it either.
        var past = pool
        past.append(.name, [UInt8](repeating: 0x61, count: room - 1))
        #expect(past.count == full && past.byteCount > TableSection.strings.maximumCount)
        past.append(.name, [0x61])
        #expect(past.count == full && past.byteCount > TableSection.strings.maximumCount)
        // Exactly the room is held.
        pool.append(.name, [UInt8](repeating: 0x61, count: room - 2))
        #expect(pool.count == full + 1 && pool.byteCount == TableSection.strings.maximumCount)
    }

    @Test func `a string of no bytes, or of more than 255, is not held, and the pool counts as past the cap`() throws {
        for length in [0, 256, 1000] {
            var pool = TablePool([TableString(kind: .team, bytes: Array("EXAMPLETM1".utf8))])
            pool.append(.name, [UInt8](repeating: 0x61, count: length))
            #expect(pool.byteCount > TableSection.strings.maximumCount, "\(length)")
            try #require(pool.count == 1, "\(length)")
            #expect(Array(pool.bytes(0)) == Array("EXAMPLETM1".utf8))
        }
    }

    @Test func `two pools are equal exactly when they hold the same strings in the same order`() {
        let strings = Self.strings(seed: 3, count: 50)
        #expect(TablePool(strings) == TablePool(strings))
        #expect(TablePool(strings) != TablePool(strings.reversed()))
        var otherKind = strings
        otherKind[10] = TableString(kind: otherKind[10].kind == .name ? .team : .name, bytes: otherKind[10].bytes)
        #expect(TablePool(strings) != TablePool(otherKind))
        // The same bytes cut into strings at another place.
        let one = TablePool([TableString(kind: .team, bytes: [1, 2]), TableString(kind: .team, bytes: [3])])
        let other = TablePool([TableString(kind: .team, bytes: [1]), TableString(kind: .team, bytes: [2, 3])])
        #expect(one.run == other.run && one != other)
    }
}
