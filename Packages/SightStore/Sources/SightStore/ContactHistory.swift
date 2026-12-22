// SPDX-License-Identifier: Apache-2.0

/// Whether contacts have been kept for long enough to say that one is the first, and how far they are from it.
///
/// Counting the minutes looks for a gap over each of them, which is slow where there are many gaps. So a count that
/// came out short is not taken again until as many more minutes were written as it lacked: each minute written adds at
/// most one to it.
struct ContactHistory: Equatable {
    /// How old, in whole minutes of observed time, the history must be before a first contact is worked out.
    static let minutesNeeded = 1440

    /// How many minutes the last count lacked, less those written since, or `nil` when it must be counted.
    private var minutesShort: Int?

    /// Whether the history is old enough, counting it only where the answer may have changed. Once it is, it stays so
    /// until the store is made again: a gap written later may lower the count, and the contacts are no fewer for it.
    mutating func isOldEnough(count: (_ limit: Int) throws -> Int) rethrows -> Bool {
        if let minutesShort {
            return minutesShort == 0
        }
        let short = try max(0, Self.minutesNeeded - count(Self.minutesNeeded))
        minutesShort = short
        return short == 0
    }

    /// Takes in that some minutes of coverage were written.
    mutating func observed(minutes: Int) {
        guard let short = minutesShort, short > 0 else { return }
        minutesShort = short > minutes ? short - minutes : nil
    }

    /// Takes in that the history may begin earlier than it did, so that minutes already written may now count.
    mutating func beginsEarlier() {
        if minutesShort != 0 {
            minutesShort = nil
        }
    }
}
