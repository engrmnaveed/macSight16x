// SPDX-License-Identifier: Apache-2.0

extension Dictionary {
    /// Gives back the room of a dictionary that is mostly empty, and says whether it did. A dictionary keeps the room
    /// it once had, however little is left in it.
    ///
    /// Mostly empty is less than a quarter of its room used, and nothing under room for 64 is worth the work. A new
    /// dictionary has room for about twice what it is made with at the most. So it is mostly empty again only once
    /// about half of that has gone, or once it has grown: one that hovers at the mark is not made anew each time.
    /// Making it anew takes in no more than the quarter that is left.
    @discardableResult
    mutating func giveBackRoom() -> Bool {
        guard capacity > 4 * Swift.max(count, 16) else { return false }
        self = Dictionary(uniqueKeysWithValues: map { ($0.key, $0.value) })
        return true
    }
}
