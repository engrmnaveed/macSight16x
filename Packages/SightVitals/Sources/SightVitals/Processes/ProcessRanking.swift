// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The first entries of a list ordered by one measure, largest first, and how many entries could not be ordered.
///
/// An entry whose figure is unknown has no place in the order: it is left out and counted in `unranked`, never put
/// last as if it were zero. Equal figures are ordered by pid and then start time, so the order does not change from
/// one pass to the next when nothing else does.
public struct ProcessRanking<Entry: Sendable & Codable & Hashable>: Sendable, Codable, Hashable {
    /// The entries, largest figure first.
    public let entries: [Entry]
    /// How many entries had no known figure for the measure, and are in no place.
    public let unranked: Int

    /// Makes a ranking.
    public init(entries: [Entry], unranked: Int) {
        self.entries = entries
        self.unranked = unranked
    }

    /// The `count` entries with the largest known figures, and the number with none.
    static func top(
        _ count: Int,
        of candidates: [Entry],
        value: (Entry) -> Observed<Double>,
        order: (Entry) -> ProcessKey
    ) -> ProcessRanking {
        var known: [Ranked] = []
        var unranked = 0
        for candidate in candidates {
            if case let .known(figure) = value(candidate), figure.isFinite {
                known.append(Ranked(entry: candidate, value: figure, order: order(candidate)))
            } else {
                unranked += 1
            }
        }
        known.sort { lhs, rhs in
            lhs.value != rhs.value ? lhs.value > rhs.value : lhs.order.precedes(rhs.order)
        }
        return ProcessRanking(entries: known.prefix(max(count, 0)).map(\.entry), unranked: unranked)
    }

    /// An entry with a known figure, and the key that orders it among equal figures.
    private struct Ranked {
        let entry: Entry
        let value: Double
        let order: ProcessKey
    }
}

extension ProcessKey {
    /// Whether this key comes before another: by pid, then by start time.
    func precedes(_ other: ProcessKey) -> Bool {
        pid != other.pid ? pid < other.pid : startMicroseconds < other.startMicroseconds
    }
}
