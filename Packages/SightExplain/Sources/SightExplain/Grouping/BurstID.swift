// SPDX-License-Identifier: Apache-2.0

/// Identifies a burst within the grouper that made it. Bursts are numbered from 1 in the order they open, so the same
/// inputs in the same order give the same numbers.
public struct BurstID: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// The burst's number: the first burst a grouper opens is 1, unless it goes on from another grouper's numbers
    /// (`BurstGrouper.init(after:)`).
    public let serial: UInt64

    /// Orders bursts by when they opened.
    public static func < (lhs: BurstID, rhs: BurstID) -> Bool {
        lhs.serial < rhs.serial
    }

    /// The number, which holds nothing observed.
    public var description: String {
        "burst \(serial)"
    }
}
