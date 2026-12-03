// SPDX-License-Identifier: Apache-2.0

import Foundation

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// Identifies one process: its pid and the moment it started. The system reuses pids; this pair is not reused.
public struct ProcessKey: Sendable, Hashable, Codable {
    /// The process identifier.
    public let pid: Int32

    /// When the process started, in whole microseconds since 1 January 1970 UTC, as the system reports it.
    ///
    /// A whole number and not a `Date`, so that two providers that see the same process make equal keys.
    public let startMicroseconds: Int64

    /// Makes a key from a pid and a start time in microseconds since 1 January 1970 UTC.
    public init(pid: Int32, startMicroseconds: Int64) {
        self.pid = pid
        self.startMicroseconds = startMicroseconds
    }

    /// Makes a key from a pid and the two parts of the start time the system reports. A time too large to
    /// hold is pinned to the largest value.
    public init(pid: Int32, startSeconds: Int64, microseconds: Int32) {
        let scaled = startSeconds.multipliedReportingOverflow(by: 1_000_000)
        let total = scaled.partialValue.addingReportingOverflow(Int64(microseconds))
        let pinned = startSeconds < 0 ? Int64.min : Int64.max
        self.init(pid: pid, startMicroseconds: scaled.overflow || total.overflow ? pinned : total.partialValue)
    }

    /// The start time as a date, for display.
    public var startDate: Date {
        Date(timeIntervalSince1970: Double(startMicroseconds) / 1_000_000)
    }
}
