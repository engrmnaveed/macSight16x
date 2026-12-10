// SPDX-License-Identifier: Apache-2.0

import Foundation

/// SplitMix64: a small generator whose output depends only on its seed.
struct TableRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    mutating func chance(_ one: Int) -> Bool {
        below(one) == 0
    }

    mutating func pick<Element>(_ elements: [Element]) -> Element {
        elements[below(elements.count)]
    }

    mutating func shuffled<Element>(_ elements: [Element]) -> [Element] {
        var result = elements
        var index = result.count
        while index > 1 {
            let other = below(index)
            index -= 1
            result.swapAt(index, other)
        }
        return result
    }
}

/// The seed and count of a random run, from `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` or the defaults.
struct FuzzRun {
    let firstSeed: UInt64
    let count: Int

    init(defaultCount: Int) {
        let environment = ProcessInfo.processInfo.environment
        firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
    }

    var seeds: [UInt64] {
        (0 ..< count).map { firstSeed &+ UInt64($0) }
    }
}
