// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// A row on its way to another place in the list of the meter's rows: which it is, how far it was dragged, and where
/// every row stands meanwhile. The list itself changes once, when the row is let go.
struct MeterRowDrag: Equatable {
    /// The place the row had, counted from 0 at the top.
    let from: Int
    /// How many rows the list has.
    let count: Int
    /// How far down the pointer went, in points; up is less than nothing.
    let distance: CGFloat

    private static let height = SettingsLayout.meterRowHeight

    /// The place the row takes when it is let go here: the one it covers most of, and never past an end.
    var place: Int {
        from + Int((travel / Self.height).rounded())
    }

    /// How far a row stands from its own place: the dragged one follows the pointer as far as the list goes, and those
    /// between its old place and its new one make room.
    func offset(at other: Int) -> CGFloat {
        if other == from {
            return travel
        }
        if other > from, other <= place {
            return -Self.height
        }
        if other < from, other >= place {
            return Self.height
        }
        return 0
    }

    /// The distance, held inside the list.
    private var travel: CGFloat {
        min(max(distance, -CGFloat(from) * Self.height), CGFloat(count - 1 - from) * Self.height)
    }
}
