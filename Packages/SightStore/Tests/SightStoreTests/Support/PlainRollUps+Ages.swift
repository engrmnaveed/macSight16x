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

    /// A day's work was done, in calls at the times given: ages are measured from one of them, but for how far that may
    /// move in a day. What was too old by then is gone. The roll-ups were made before it.
    mutating func retain(from new: Double, asked times: [Double]) throws {
        let allowed = times.map { time in
            reference.map { max($0, min(time, $0 + 2 * Self.day)) } ?? time
        }
        try #require(allowed.contains { abs($0 - new) < 1 }, "ages are measured from \(new)")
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
