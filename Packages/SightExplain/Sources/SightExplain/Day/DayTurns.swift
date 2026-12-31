// SPDX-License-Identifier: Apache-2.0

/// Whose turn it is to read a day that several pages ask for: one at a time, in the order they asked. A source goes on
/// from one position, so of two reads at once one would be told twice what the other was told.
///
/// Whoever keeps the day has one of these, and each ask takes its turn, or waits for it, and leaves it at its end. One
/// that is wanted no longer leaves it at once, whether it waits or reads: what its source still owes it holds up
/// nobody.
struct DayTurns {
    private var asks = 0
    private var holder: Int?
    private var waiting: [(ask: Int, turn: CheckedContinuation<Void, Never>)] = []

    /// How many asks wait for their turn. For tests.
    var waitingCount: Int {
        waiting.count
    }

    /// The number of a new ask.
    mutating func ask() -> Int {
        asks += 1
        return asks
    }

    mutating func forget() {
        holder = nil
        for entry in waiting {
            entry.turn.resume()
        }
        waiting = []
    }

    /// Gives an ask the turn if nobody has it, and says whether it did. If not, it is to `wait(_:until:)`.
    mutating func take(_ ask: Int) -> Bool {
        guard holder == nil else { return false }
        holder = ask
        return true
    }

    /// Has an ask wait. `turn` is resumed when it is its turn, or when it left before that.
    mutating func wait(_ ask: Int, until turn: CheckedContinuation<Void, Never>) {
        waiting.append((ask, turn))
    }

    /// An ask is over, or is wanted no longer. If it had the turn, the one that has waited the longest has it now.
    mutating func leave(_ ask: Int) {
        if holder == ask {
            let next = waiting.isEmpty ? nil : waiting.removeFirst()
            holder = next?.ask
            next?.turn.resume()
        } else if let place = waiting.firstIndex(where: { $0.ask == ask }) {
            waiting.remove(at: place).turn.resume()
        }
    }
}
