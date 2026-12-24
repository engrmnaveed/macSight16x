// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// Which bursts are worded together, so that a line is worded once and again only when it can read otherwise
/// (`ActivityWording`, views.md §13.5 and §13.8).
extension ActivityWording {
    /// Whether a burst's line reads against the time: flowing, with a connection still open, and not a first contact,
    /// so it reads "is talking to" or "was last seen …" by the watermark (`ConnectionForm`). No other line goes by the
    /// watermark at all.
    static func readsAgainstTime(_ burst: Burst) -> Bool {
        guard case .flowing = burst.line else { return false }
        return burst.connections > 0 && burst.openConnections > 0 && burst.firstContact.forActor != .known(true)
    }

    /// A run in its parts: the bursts that do not read against the time together, then each that does alone.
    static func parts(of run: [Burst]) -> [[Burst]] {
        let settled = run.filter { !readsAgainstTime($0) }
        return (settled.isEmpty ? [] : [settled]) + run.filter(readsAgainstTime).map { [$0] }
    }

    /// The runs one line can never join across: each subject's bursts by first sighting, a run going on while a burst
    /// was first seen no later than the latest activity of the run so far.
    static func runs(of bursts: [Burst]) -> [[Burst]] {
        struct Who: Hashable {
            let actor: ActorID
            let session: SessionID?
        }
        return runs(
            of: bursts,
            who: { Who(actor: $0.subject.id, session: $0.subject.session) },
            first: \.firstSighting.time,
            last: \.lastActivity,
            before: { ($0.firstSighting.time, $0.id) < ($1.firstSighting.time, $1.id) }
        )
    }

    /// The runs of items, by who they are, when each was first seen and last active, and their order at one time.
    ///
    /// `ConnectionTimeline` joins one subject's "talked to" bursts while each was first seen no later than the latest
    /// activity of those before it in the same order. A run here applies that rule to all of a subject's bursts, so
    /// its latest activity at each step is at least that of the "talked to" bursts alone: a burst those would join, a
    /// run joins too, and no joined line crosses two runs (`ActivityRunTests`).
    static func runs<Item, Who: Hashable>(
        of items: [Item],
        who: (Item) -> Who,
        first: (Item) -> Date,
        last: (Item) -> Date,
        before: (Item, Item) -> Bool
    ) -> [[Item]] {
        var byWho: [Who: [Item]] = [:]
        for item in items {
            byWho[who(item), default: []].append(item)
        }
        var runs: [[Item]] = []
        for group in byWho.values {
            var end = Date.distantPast
            var run: [Item] = []
            for item in group.sorted(by: before) {
                if !run.isEmpty, first(item) > end {
                    runs.append(run)
                    run = []
                }
                end = run.isEmpty ? last(item) : max(end, last(item))
                run.append(item)
            }
            if !run.isEmpty {
                runs.append(run)
            }
        }
        return runs
    }
}
