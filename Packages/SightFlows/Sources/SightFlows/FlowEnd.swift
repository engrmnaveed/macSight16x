// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How a stored connection ended: a time, whether it is the moment it closed, and whether the store placed it inside a
/// gap because nothing said when it closed.
public struct FlowEnd: Sendable, Hashable {
    /// The moment it closed if `isExact`; otherwise when it was found gone, or, inside a gap, the gap's end.
    public let time: Date

    /// Whether `time` is the moment it closed.
    public let isExact: Bool

    /// Whether the store ended it inside a gap: a resync neither restated nor ended it, or a run ended with it open.
    /// Its end is then known no better than the gap, and its final counts are not known.
    public let isInsideGap: Bool

    /// Makes an end, or refuses one that is not a number, or one inside a gap that says it is exact.
    public init(time: Date, isExact: Bool, isInsideGap: Bool) throws(FlowValueRefusal) {
        try FlowTime.check(time)
        try Self.check(isExact: isExact, isInsideGap: isInsideGap)
        self.time = time
        self.isExact = isExact
        self.isInsideGap = isInsideGap
    }

    private static func check(isExact: Bool, isInsideGap: Bool) throws(FlowValueRefusal) {
        guard !(isExact && isInsideGap) else { throw .exactEndInsideGap }
    }
}

/// The rule every stored time keeps.
enum FlowTime {
    /// Refuses a time that is not a finite number.
    static func check(_ times: Date...) throws(FlowValueRefusal) {
        for time in times {
            try check(interval: time.timeIntervalSince1970)
        }
    }

    /// Refuses a span that is not a finite number.
    static func check(interval: Double) throws(FlowValueRefusal) {
        guard interval.isFinite else { throw .timeNotFinite }
    }
}
