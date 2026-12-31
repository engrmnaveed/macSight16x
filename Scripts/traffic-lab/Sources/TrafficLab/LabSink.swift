// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import SightNet

/// A span the pipeline would have stored as not observed.
struct LabGap: Sendable, Hashable {
    let from: Duration
    let to: Duration
}

/// Where the pipeline writes in the lab: the store's place, in memory, for as long as the lab runs. It holds the lab's
/// own connections alone. It takes what the store takes, and counts what the store would have refused.
actor LabSink: FlowSink {
    nonisolated let hold: FlowHold? = nil
    nonisolated let givesFarEnds = true

    private struct Row {
        var facts: FlowFacts
        var attribution: FlowAttribution
        var isOver: Bool
    }

    private let owners: [UInt16: LabOwner]
    private let clock: LabClock
    private var rows: [ConnectionID: Row] = [:]
    private var gaps: [LabGap] = []
    private var runs: Int64 = 0

    /// How many changes were of a connection that is not there, or opened one that is.
    private(set) var refused = 0

    /// Makes an empty one. `owners` are the ports of the lab's server.
    init(owners: [UInt16: LabOwner], clock: LabClock) {
        self.owners = owners
        self.clock = clock
    }

    /// The connections first seen before a time, which are then no longer held. Asked long after that time, while
    /// nothing lives so long, it should give none that has not ended.
    func takeSightings(before time: Duration) -> [Sighting] {
        var taken: [Sighting] = []
        for (id, row) in rows {
            let one = Sighting(row.facts, row.attribution, isOver: row.isOver, owners: owners, clock: clock)
            if one.firstSeen <= time {
                taken.append(one)
                rows[id] = nil
            }
        }
        return taken
    }

    /// How many connections it holds that have not ended.
    var open: Int {
        rows.values.count { !$0.isOver }
    }

    /// The gaps of the connections' stream since this was last asked.
    func takeGaps() -> [LabGap] {
        defer { gaps = [] }
        return gaps
    }

    // MARK: - What the pipeline calls

    func leftOpen() -> FlowLeftovers {
        .none
    }

    func openRun(_: FlowRun) -> FlowRunID {
        runs += 1
        return FlowRunID(rawValue: runs)
    }

    func write(_ batch: FlowBatch) {
        for change in batch.changes {
            take(change)
        }
        for gap in batch.gaps where gap.stream == .connections {
            gaps.append(LabGap(from: clock.time(of: gap.gap.from), to: clock.time(of: gap.gap.to)))
        }
    }

    func scrubFarEnds(of _: BrowserList) -> FlowScrubResult {
        FlowScrubResult(connections: 0, compaction: .notOwed)
    }

    let compaction = FlowCompaction.notOwed

    func prepareToQuit(rebuilding _: Bool) {}

    func compactIfOwed() -> FlowCompaction {
        .notOwed
    }

    private func take(_ change: FlowChange) {
        switch change {
        case let .opened(opening):
            refused += rows[opening.facts.connection] == nil ? 0 : 1
            rows[opening.facts.connection] = Row(
                facts: opening.facts, attribution: opening.attribution, isOver: opening.facts.end != nil
            )
        case let .updated(facts):
            revise(facts.connection) { row in
                row.facts = facts
                row.isOver = facts.end != nil
            }
        case let .endedInsideGap(end):
            revise(end.connection) { $0.isOver = true }
        case let .revised(revision):
            revise(revision.connection) { row in
                row.attribution = revision.attribution
                if !revision.keepsFarEnd {
                    row.facts = row.facts.farEndNotKept()
                }
            }
        }
    }

    private func revise(_ connection: ConnectionID, _ change: (inout Row) -> Void) {
        guard var row = rows[connection] else {
            refused += 1
            return
        }
        change(&row)
        rows[connection] = row
    }
}
