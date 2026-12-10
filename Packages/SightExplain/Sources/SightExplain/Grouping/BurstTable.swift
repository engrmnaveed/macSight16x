// SPDX-License-Identifier: Apache-2.0

/// The bursts not closed, kept in an array and found by their identifier, so that a burst is read and changed where it
/// lies.
///
/// A dictionary of bursts would hand out a copy on every read, a dozen reference counts each time, and a copy changed
/// while the dictionary holds the original would copy its set of open connections whole. Its order is not the order
/// the bursts opened: a burst taken out is replaced by the last.
struct BurstTable: Sendable {
    private(set) var all: [BurstState] = []
    private var slots: [BurstID: Int] = [:]

    var count: Int {
        all.count
    }

    func contains(_ id: BurstID) -> Bool {
        slots[id] != nil
    }

    /// Reads a burst where it lies, or gives `nil` for one that is closed.
    func read<Result>(_ id: BurstID, _ body: (BurstState) -> Result) -> Result? {
        guard let slot = slots[id] else { return nil }
        return body(all[slot])
    }

    /// Changes a burst where it lies, or does nothing for one that is closed.
    @discardableResult
    mutating func change<Result>(_ id: BurstID, _ body: (inout BurstState) -> Result) -> Result? {
        guard let slot = slots[id] else { return nil }
        return body(&all[slot])
    }

    mutating func insert(_ state: BurstState) {
        slots[state.id] = all.count
        all.append(state)
    }

    /// Takes a burst out, and gives it back.
    mutating func remove(_ id: BurstID) -> BurstState? {
        guard let slot = slots.removeValue(forKey: id) else { return nil }
        let last = all.removeLast()
        guard slot < all.count else { return last }
        let removed = all[slot]
        all[slot] = last
        slots[last.id] = slot
        return removed
    }
}
