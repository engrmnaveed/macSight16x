// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

/// The number each place of the destinations list goes by on the page (`NetworkRow.Identity`), so that a row keeps its
/// place, its focus and its open state from one read to the next, and says nothing of the host or the address it
/// stands for.
///
/// A number is never given to anything else: what leaves the list and comes back has a new one. Only what the last read
/// listed is kept, so it never grows past the list. It is a value: a read works on a copy, and the feed keeps the copy
/// of a read it publishes, so a read that was dropped takes no number and gives none away. (The Agents list's numbers
/// go by the same rules, `AgentsIdentities`.)
struct NetworkIdentities: Sendable {
    private var numbers: [LedgerPlace: UInt64] = [:]
    private var listed: [LedgerPlace: UInt64] = [:]
    private var last: UInt64 = 0

    /// The identity of a place's row, the one it had at the read before if it was listed then.
    mutating func identity(of place: LedgerPlace) -> NetworkRow.Identity {
        NetworkRow.Identity(String(number(of: place)))
    }

    private mutating func number(of place: LedgerPlace) -> UInt64 {
        if let number = listed[place] ?? numbers[place] {
            listed[place] = number
            return number
        }
        last += 1
        listed[place] = last
        return last
    }

    /// Ends a read: what it did not list is forgotten.
    mutating func endRead() {
        numbers = listed
        listed = [:]
    }
}
