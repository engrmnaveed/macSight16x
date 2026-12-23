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

    /// How far ages may be measured from at once: nothing is too old by then, and neither the day last done nor the
    /// newest connection is before it. `nil` where nothing says so. What the plain model does not hold, a contact say,
    /// may keep the store from moving as far.
    private func furthestFree(lastDay: Double?) -> Double? {
        guard let lastDay, let newest = connections.values.map(\.firstSeen).max() else { return nil }
        let ended = connections.values.filter(\.hasEnded).map { $0.firstSeen + 30 * Self.day }
        let rolled = Self.tiers.flatMap { tier in
            (stored[tier] ?? [:]).keys.map { Double($0 - Made.minute) + (Self.kept[tier] ?? 0) }
        }
        return (ended + rolled + [lastDay, newest]).min()
    }

    /// A day's work was done, in calls at the times given: ages are measured from one of them, but for how far that may
    /// move in a day. What was too old by then is gone. The roll-ups were made before it. The start of the day whose
    /// work was done before it is given as well.
    mutating func retain(from new: Double, asked times: [Double], lastDay: Double?) throws {
        let allowed = times.map { time in
            reference.map { max($0, min(time, $0 + 2 * Self.day)) } ?? time
        }
        if let furthest = furthestFree(lastDay: lastDay), let slow = allowed.max(), new > slow + 1 {
            try #require(new < furthest + 1 && new < (times.max() ?? 0) + 1, "ages are measured from \(new)")
            note("moved by more than two days")
        } else {
            try #require(allowed.contains { abs($0 - new) < 1 }, "ages are measured from \(new)")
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
