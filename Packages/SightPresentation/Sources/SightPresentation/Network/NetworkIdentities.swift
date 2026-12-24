// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

/// The number each place or program of the destinations card goes by on the page (`NetworkRow.Identity`), so that a row
/// keeps its place, its focus and its open state from one page to the next, and says nothing of the host, the address
/// or the program it stands for.
///
/// Each has one from the first page it shows on for as long as the day lists it, whether it shows or is behind
/// "Show all": so a page that was made and never published takes no row's number from it. A number is never given to
/// anything else: a place that leaves the day and comes back has a new one. What the day does not list is forgotten,
/// so the numbers never grow past the day.
struct NetworkIdentities: Sendable {
    /// What a row stands for: a place, or a program on a day shown by program.
    enum Key: Hashable {
        case place(LedgerPlace)
        case program(LedgerProgram.Key)
    }

    private var numbers: [Key: UInt64] = [:]
    private var last: UInt64 = 0

    /// The identity of a row, the one it had before if the day has listed what it stands for since.
    mutating func identity(of key: Key) -> NetworkRow.Identity {
        NetworkRow.Identity(String(number(of: key)))
    }

    private mutating func number(of key: Key) -> UInt64 {
        if let number = numbers[key] {
            return number
        }
        last += 1
        numbers[key] = last
        return last
    }

    /// Whether nothing has a number now.
    var isEmpty: Bool {
        numbers.isEmpty
    }

    /// Forgets everything but what the day lists.
    mutating func keep(_ keys: [Key]) {
        var kept: [Key: UInt64] = [:]
        for key in keys {
            kept[key] = numbers[key]
        }
        numbers = kept
    }
}
