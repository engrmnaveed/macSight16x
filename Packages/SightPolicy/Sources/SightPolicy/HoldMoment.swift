// SPDX-License-Identifier: Apache-2.0

/// A moment in the life of a hold, on two clocks. The policy reads neither: the caller passes the moment in.
///
/// Every deadline is kept on the steady clock, so setting the Mac's clock moves none of them. The wall clock is for
/// grants and for what is recorded.
public struct HoldMoment: Sendable, Hashable, Codable {
    /// Microseconds on a clock that only goes forward and counts the time asleep. The app and the filter must read the
    /// same one: a deadline made in one is compared in the other.
    public let steady: Int64

    /// The same moment on the wall clock.
    public let wall: PolicyTime

    /// Makes a moment from its reading on each clock.
    public init(steady: Int64, wall: PolicyTime) {
        self.steady = steady
        self.wall = wall
    }

    /// The steady reading a number of seconds after `steady`, held at the largest reading instead of overflowing.
    static func steady(_ steady: Int64, plusSeconds seconds: UInt16) -> Int64 {
        let sum = steady.addingReportingOverflow(Int64(seconds) * PolicyTime.microsecondsPerSecond)
        return sum.overflow ? .max : sum.partialValue
    }

    /// The moment the steady clock reads `other`, with the wall clock taken to have run evenly from this moment. So a
    /// deadline has one date, whoever works it out and however late.
    func moved(toSteady other: Int64) -> HoldMoment {
        let difference = other.subtractingReportingOverflow(steady)
        let amount = difference.overflow ? (other > steady ? Int64.max : .min) : difference.partialValue
        return HoldMoment(steady: other, wall: wall.adding(microseconds: amount))
    }
}
