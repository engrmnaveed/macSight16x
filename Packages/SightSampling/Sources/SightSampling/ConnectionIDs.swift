// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

/// Makes connection identifiers that are never used twice: the first eight bytes of a base, then a count.
///
/// A provider takes a random base when it starts, so identifiers from two runs do not meet; tests fix the base, so
/// their identifiers are the same on every run. Pure: it reads no clock and no random source of its own.
public struct ConnectionIDs: Sendable, Hashable {
    /// The base the identifiers are made from.
    public let base: UUID

    /// How many identifiers it has made.
    public private(set) var issued: UInt64 = 0

    /// Makes a source of identifiers from a base.
    public init(base: UUID) {
        self.base = base
    }

    /// The next identifier.
    public mutating func next() -> ConnectionID {
        let count = issued
        issued += 1
        var bytes = base.uuid
        withUnsafeMutableBytes(of: &bytes) { raw in
            for index in 0 ..< 8 {
                raw[8 + index] = UInt8(truncatingIfNeeded: count >> UInt64(56 - 8 * index))
            }
        }
        return ConnectionID(rawValue: UUID(uuid: bytes))
    }
}
