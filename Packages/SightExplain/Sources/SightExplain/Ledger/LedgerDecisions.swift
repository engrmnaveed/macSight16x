// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// What the policy did with an entry's connections, by each one's latest record, so that a word for the entry is never
/// weaker than what happened to one of them.
///
/// It keeps apart what a status word needs apart (`VerdictWord`): the connections that were in no hold, by decision,
/// and those that were in one, by how the hold stands or ended and by what was decided for each since. A record that
/// says nothing of a hold an earlier one gave does not take the hold away, as for a line of the timeline.
public struct LedgerDecisions: Sendable, Equatable {
    /// The connections that were in no hold.
    public let withoutHold: Burst.Decisions

    /// The connections that were in a hold, one element for each outcome there is, in the order of
    /// `HoldFacts.Outcome.allCases`.
    public let holds: [LedgerHold]

    /// Counts groups of connections, or refuses a count that is not above zero. Groups that say the same are added up.
    public init(_ groups: some Sequence<Group>) throws(LedgerRefusal) {
        let groups = Array(groups)
        // Refuses a sum past what an `Int` holds, so the counts below can be added up.
        _ = try LedgerEntry.sum(groups.map(\.connections), and: [])
        var tally = LedgerDecisionTally()
        for group in groups {
            tally.count(group)
        }
        self.init(tally)
    }
}

public extension LedgerDecisions {
    /// Connections that one thing is true of: the same verdict and reason, the same hold outcome or none, and all open
    /// or all ended.
    struct Group: Sendable, Hashable {
        /// What the policy decided, or `nil` when nothing decided: no filter ran.
        public let verdict: Verdict?

        /// Why, or `nil` when the reason is not given.
        public let reason: ReasonCode?

        /// How their hold stands or ended, or `nil` when they were in none.
        public let hold: HoldFacts.Outcome?

        /// Whether they are open as far as the provider knows.
        public let isOpen: Bool

        /// How many there are.
        public let connections: Int

        /// Makes a group.
        public init(verdict: Verdict?, reason: ReasonCode?, hold: HoldFacts.Outcome?, isOpen: Bool, connections: Int) {
            self.verdict = verdict
            self.reason = reason
            self.hold = hold
            self.isOpen = isOpen
            self.connections = connections
        }
    }
}

/// The connections of an entry whose hold stands or ended one way.
public struct LedgerHold: Sendable, Equatable {
    /// How the hold stands or ended.
    public let outcome: HoldFacts.Outcome

    /// What was decided for the connections, by each one's latest record: a connection the person let through can have
    /// been stopped since.
    public let decisions: Burst.Decisions

    /// How many of them are open. A hold that waits with none open closed with no answer known.
    public let openConnections: Int
}

/// Decisions as they are added up, in any order.
struct LedgerDecisionTally: Sendable {
    /// What is counted together.
    struct Key: Hashable {
        let decision: Burst.Decision
        let hold: HoldFacts.Outcome?
        let isOpen: Bool
    }

    private(set) var counts: [Key: Int] = [:]

    mutating func count(_ group: LedgerDecisions.Group) {
        let decision = Burst.Decision(verdict: group.verdict, reason: group.reason)
        counts[Key(decision: decision, hold: group.hold, isOpen: group.isOpen), default: 0] += group.connections
    }

    /// Adds the decisions another tally added up.
    mutating func merge(_ other: LedgerDecisionTally) {
        counts.merge(other.counts, uniquingKeysWith: +)
    }

    /// The decisions of the connections whose hold is `hold`, or that were in none.
    fileprivate func decisions(_ hold: HoldFacts.Outcome?) -> Burst.Decisions {
        var tally = BurstTally.Decisions()
        for (key, count) in counts where key.hold == hold {
            tally.count(key.decision, count)
        }
        return tally.value
    }

    fileprivate func openConnections(_ hold: HoldFacts.Outcome) -> Int {
        counts.reduce(0) { $1.key.hold == hold && $1.key.isOpen ? $0 + $1.value : $0 }
    }
}

extension LedgerDecisions {
    /// How many connections were noted, in a hold or in none.
    var noted: Int {
        holds.reduce(withoutHold.noted) { $0 + $1.decisions.noted }
    }

    init(_ tally: LedgerDecisionTally) {
        withoutHold = tally.decisions(nil)
        holds = HoldFacts.Outcome.allCases.compactMap { outcome in
            guard tally.counts.keys.contains(where: { $0.hold == outcome }) else { return nil }
            return LedgerHold(
                outcome: outcome,
                decisions: tally.decisions(outcome),
                openConnections: tally.openConnections(outcome)
            )
        }
    }
}

extension Burst.Decisions {
    /// How many connections it counts.
    var connections: Int {
        passedInScope + passedOtherwise + noted + held + stopped + notDecided
    }
}
