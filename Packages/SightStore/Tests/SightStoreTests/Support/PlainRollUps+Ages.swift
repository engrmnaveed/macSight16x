// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// What grows too old, worked out a second time: a plain reading of store.md §15.11.
extension PlainRollUps {
    private static let day = 86400.0

    /// How long a minute and an hour are kept.
    private static let kept: [Int64: Double] = [60: 31 * day, 3600: 365 * day]

    /// Whether a minute or an hour is past the time it is kept for.
    func isPast(_ start: Int64, _ tier: Int64) -> Bool {
        guard let reference, let kept = Self.kept[tier] else { return false }
        return Double(start - Made.minute) < reference - kept
    }

    /// The latest time that Sight's own runs vouch for, by the clock of these worlds, which is always right: from the
    /// last run that began four weeks before on, up to the first pause of more than eight days.
    private func vouched(at time: Double) -> Double? {
        guard var last = runs.lastIndex(where: { $0.lowerBound <= time - 28 * Self.day }) else { return nil }
        while last + 1 < runs.count, runs[last + 1].lowerBound <= runs[last].upperBound + 8 * Self.day {
            last += 1
        }
        let read = runs[last].upperBound
        return time <= read + 8 * Self.day ? time : read
    }

    /// A day's work was done, in calls at the times given: ages are measured from one of them, but for how far that may
    /// move in a day. What was too old by then is gone. The roll-ups were made before it.
    mutating func retain(from new: Double, asked times: [Double]) throws {
        let allowed = times.map { time in
            guard let reference else { return time }
            return max(reference, min(time, max(reference, vouched(at: time) ?? reference) + 2 * Self.day))
        }
        try #require(allowed.contains { abs($0 - new) < 1 }, "ages are measured from \(new)")
        if let reference, new > reference + 2 * Self.day + 1 {
            note("moved by more than two days")
        }
        if new < (times.first ?? new) - 3 * Self.day {
            note("it had been off for days")
        }
        reference = new
        let cut = new - 30 * Self.day
        let gone = connections.filter { $0.value.firstSeen < cut && ($0.value.end ?? .infinity) < cut }
        delete(Array(gone.keys))
        gone.forEach { _ in note("too old") }
        for tier in Self.tiers {
            stored[tier] = stored[tier]?.filter { !isPast($0.key, tier) }
        }
        everOpened = everOpened.filter { !isPast($0.key, 60) }
        for connection in connections.values where isPast(Self.start(of: connection.firstSeen, 60), 60) {
            note(connection.hasEnded ? "ended after its minute was gone" : "open after its minute was gone")
        }
    }
}
