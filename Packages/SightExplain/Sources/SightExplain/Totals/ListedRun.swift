// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore

/// A session going on as the Agents list has it: its run, and what its connections add up to today.
public struct ListedRun: Sendable, Equatable {
    /// The run, with its connections counted into whether it is working.
    public let run: AgentRun

    /// What it reached and sent today, or `nil` when it made no connection: nothing is said then, and never "0".
    public let totals: ServiceTotals?

    /// What tells it from another session of its agent, or `nil`.
    let tellApart: SessionTellApart?
}

public extension ListedRun {
    /// Which group of the list the run is in.
    var group: AgentGroup {
        AgentGroup(run)
    }
}

extension ListedRun {
    /// The sessions of a reading as rows, in the order the list has them, and how many were left out because their
    /// parts cannot be right (`AgentsInputRefusal`): a refused session is never repaired. A page has them by way of
    /// `ListedDay`, which gives this the day and the watermark they are read with.
    ///
    /// The order (the lead's ruling Q17 on M2-12): the agents working, then those idle, then those Sight cannot tell
    /// (ruling Q23), then the bots; within a group, by what each sent, the most first, a lower bound by the least it
    /// may be, which is what its row says; then those whose amount is not known, by when each began; and where all of
    /// that is the same, by what tells two sessions apart (`SessionTellApart`). The order is total, so the rows never
    /// shuffle. A session given twice is listed once. `countedSince` is the reading's
    /// (`AgentsReading.connectionsCountedSince`).
    public static func listed(
        _ sessions: [OngoingSession],
        today: ActorsToday,
        at watermark: Watermark,
        countedSince: Observed<Date>
    ) -> (rows: [ListedRun], refused: Int) {
        var seen: Set<BurstKey.Subject> = []
        var rows: [ListedRun] = []
        var refused = 0
        for session in sessions where seen.insert(BurstKey.Subject(session.subject)).inserted {
            do throws(AgentsInputRefusal) {
                let run = try session.run(today: today, at: watermark, countedSince: countedSince)
                let totals = today.totals(of: session.subject, during: LedgerScope.Life(start: session.start))
                rows.append(ListedRun(run: run, totals: totals, tellApart: session.tellApart))
            } catch {
                refused += 1
            }
        }
        return (rows.sorted { $0.comesBefore($1) }, refused)
    }

    /// Whether this row is listed before another.
    func comesBefore(_ other: ListedRun) -> Bool {
        let places = (place, other.place)
        if places.0 != places.1 {
            return places.0 < places.1
        }
        switch (totals?.sent.said?.number, other.totals?.sent.said?.number) {
        case let (mine?, theirs?):
            if mine != theirs {
                return mine > theirs
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            let starts = (run.start.firstSeen, other.run.start.firstSeen)
            if starts.0 != starts.1 {
                return starts.0 < starts.1
            }
        }
        return tellsApart(from: other)
    }

    /// The place of the run's group among the groups.
    private var place: Int {
        switch group {
        case .working: 0
        case .idle: 1
        case .running: 2
        case .bots: 3
        }
    }

    /// The last of the order: what tells the sessions apart, one that has it before one that has not, then when each
    /// began and the session's identifier, so that two rows are never in no order.
    private func tellsApart(from other: ListedRun) -> Bool {
        switch (tellApart, other.tellApart) {
        case let (mine?, theirs?):
            if mine != theirs {
                return mine < theirs
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }
        return began(before: other)
    }

    /// Whether the run began before another, or has the smaller identifier where both began at one moment: an order of
    /// two sessions that never changes while both go on.
    func began(before other: ListedRun) -> Bool {
        let starts = (run.start.firstSeen, other.run.start.firstSeen)
        if starts.0 != starts.1 {
            return starts.0 < starts.1
        }
        return identifier < other.identifier
    }

    private var identifier: String {
        (run.subject.session?.rawValue.uuidString ?? "") + run.subject.id.rawValue.uuidString
    }
}

extension ListedRun: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<listed run>"
}
