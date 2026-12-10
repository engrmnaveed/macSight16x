// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Keeps one row of the meter from flickering at a boundary (spike S5 §6.2).
///
/// A row changes level only when its value is past the boundary by `MeterBoundaries.margin`, or has stayed past it
/// for `MeterBoundaries.readsToChange` reads in a row. A value far past one boundary and just past the next moves
/// as far as the margin allows at once, and the rest of the way on the next read past. Reads are counted by the time
/// they were read, so the same reading seen at two wakeups counts once. The first value, and the first after a
/// stretch with none, shows at once.
struct MeterRowDamper: Sendable, Equatable {
    /// The level the row shows, or `nil` while it has no value.
    private(set) var level: Int?

    /// Which way the reads past a boundary lie: 1 above the shown level, -1 below, 0 none.
    private var pendingDirection = 0

    /// How many reads in a row have been past a boundary that way.
    private var pendingReads = 0

    /// When the last reading taken was read.
    private var lastRead: Date?

    /// Takes a reading, on the row's own scale, and returns the level to show. `levels` maps a value to a level.
    mutating func take(_ reading: MeterRowReading, levels: (Double) -> Int) -> Int {
        let raw = levels(reading.value)
        let isNewRead = reading.time != lastRead
        lastRead = reading.time
        guard let shown = level else {
            level = raw
            clearPending()
            return raw
        }
        guard raw != shown else {
            clearPending()
            return shown
        }
        let direction = raw > shown ? 1 : -1
        if isNewRead {
            pendingReads = pendingDirection == direction ? pendingReads + 1 : 1
            pendingDirection = direction
        }
        if pendingReads >= MeterBoundaries.readsToChange {
            level = raw
            clearPending()
            return raw
        }
        // The level the value still gives with the margin taken off, toward the shown level.
        let past = levels(reading.value - Double(direction) * MeterBoundaries.margin)
        if (past - shown) * direction > 0 {
            level = past
            if past == raw {
                clearPending()
            }
        }
        return level ?? raw
    }

    /// The row has no value now: it is unlit, and its next value shows at once.
    mutating func clear() {
        level = nil
        lastRead = nil
        clearPending()
    }

    private mutating func clearPending() {
        pendingDirection = 0
        pendingReads = 0
    }
}
