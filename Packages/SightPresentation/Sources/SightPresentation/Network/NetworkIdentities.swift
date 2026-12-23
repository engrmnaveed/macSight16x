// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

/// The number each place of the destinations list goes by on the page (`NetworkRow.Identity`), so that a row keeps its
/// place, its focus and its open state from one page to the next, and says nothing of the host or the address it
/// stands for.
///
/// A place has one from the first page it shows on for as long as the day lists it, whether it shows or is behind
/// "Show all": so a page that was made and never published takes no row's number from it. A number is never given to
/// anything else: a place that leaves the day and comes back has a new one. What the day does not list is forgotten,
/// so the numbers never grow past the day.
struct NetworkIdentities: Sendable {
    private var numbers: [LedgerPlace: UInt64] = [:]
    private var last: UInt64 = 0

    /// The identity of a place's row, the one it had before if the day has listed it since.
    mutating func identity(of place: LedgerPlace) -> NetworkRow.Identity {
        NetworkRow.Identity(String(number(of: place)))
    }

    private mutating func number(of place: LedgerPlace) -> UInt64 {
        if let number = numbers[place] {
            return number
        }
        last += 1
        numbers[place] = last
        return last
    }

    /// Whether no place has a number now.
    var isEmpty: Bool {
        numbers.isEmpty
    }

    /// Forgets every place but those the day lists.
    mutating func keep(_ places: [LedgerPlace]) {
        var kept: [LedgerPlace: UInt64] = [:]
        for place in places {
            kept[place] = numbers[place]
        }
        numbers = kept
    }
}
