// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// What the rules of Names.swift must leave alone in Filter/ and Shared/: an initializer reached through self, super or
// a type, names that only start or end like a refused one, and reading bytes. Nothing in this file is marked. This file
// is never built: no target or package includes Scripts/fixtures.

import Foundation

struct Pair {
    var high: UInt64
    var low: UInt64

    init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    init() {
        self.init(high: 0, low: 0)
    }
}

class Base {
    init() {}
}

final class Derived: Base {
    override init() {
        super.init()
    }
}

func allowedInitializers(_ value: Int, _ other: Any) -> [Any] {
    [
        Pair.init(high: 1, low: 2),
        // swiftlint:disable:next syntactic_sugar
        Array<Int>.init(repeating: 0, count: 1),
        [Int].init(repeating: 0, count: 1),
        type(of: other).self,
        // swiftlint:disable:next syntactic_sugar
        Optional<Int>.init(value),
        Data.init(count: 1),
        (value as Int?)?.description ?? "",
    ]
}

func allowedReading(_ number: UInt32) -> Int {
    // Names that only start like a refused one: pointeeCount and storeBytesLater are not the names.
    let pointeeCount = withUnsafeBytes(of: number) { $0.count }
    let storeBytesLater = withUnsafeBytes(of: number) { Data($0) }
    return pointeeCount + storeBytesLater.count
}
