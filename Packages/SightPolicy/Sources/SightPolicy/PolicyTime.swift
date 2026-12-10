// SPDX-License-Identifier: Apache-2.0

/// A moment on the wall clock, in whole microseconds since 1 January 1970 UTC.
///
/// A whole number, so that a time compiled into the decision table and compared in the filter is exact. The policy
/// never reads a clock: whoever evaluates passes "now" in.
public struct PolicyTime: Sendable, Hashable, Comparable, Codable {
    /// Microseconds in one second.
    public static let microsecondsPerSecond: Int64 = 1_000_000

    /// Microseconds since 1 January 1970 UTC.
    public let microseconds: Int64

    /// Makes a time from microseconds since 1 January 1970 UTC.
    public init(microseconds: Int64) {
        self.microseconds = microseconds
    }

    /// The time a number of microseconds later, held at the largest or smallest time instead of overflowing.
    public func adding(microseconds amount: Int64) -> PolicyTime {
        let sum = microseconds.addingReportingOverflow(amount)
        guard sum.overflow else { return PolicyTime(microseconds: sum.partialValue) }
        return PolicyTime(microseconds: amount > 0 ? .max : .min)
    }

    /// Orders times, earlier first.
    public static func < (lhs: PolicyTime, rhs: PolicyTime) -> Bool {
        lhs.microseconds < rhs.microseconds
    }

    /// Decodes a time from its number of microseconds.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(microseconds: container.decode(Int64.self))
    }

    /// Encodes the time as its number of microseconds.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(microseconds)
    }
}
