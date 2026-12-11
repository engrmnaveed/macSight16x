// SPDX-License-Identifier: Apache-2.0

/// The order of use: remembered processes are linked from the one used least recently, which is dropped first when
/// the memory is full, to the one used most recently.
extension AttributionMemory {
    /// Counts a slot as used now.
    mutating func touch(_ slot: Int) {
        guard slot != newest else { return }
        unlink(slot)
        append(slot)
    }

    /// Puts a slot last, as the one used most recently.
    mutating func append(_ slot: Int) {
        slots[slot].older = newest
        slots[slot].newer = Self.none
        if newest != Self.none {
            slots[newest].newer = slot
        } else {
            oldest = slot
        }
        newest = slot
    }

    /// Takes a slot out of the order, joining its neighbours.
    mutating func unlink(_ slot: Int) {
        let older = slots[slot].older
        let newer = slots[slot].newer
        if older != Self.none {
            slots[older].newer = newer
        } else {
            oldest = newer
        }
        if newer != Self.none {
            slots[newer].older = older
        } else {
            newest = older
        }
        slots[slot].older = Self.none
        slots[slot].newer = Self.none
    }

    /// Points the neighbours of a slot that moved from `old` to `new` at its new place.
    mutating func relink(from old: Int, to new: Int) {
        let older = slots[new].older
        let newer = slots[new].newer
        if older != Self.none {
            slots[older].newer = new
        } else if oldest == old {
            oldest = new
        }
        if newer != Self.none {
            slots[newer].older = new
        } else if newest == old {
            newest = new
        }
    }
}
