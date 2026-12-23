// SPDX-License-Identifier: Apache-2.0

import SightPolicy

public extension Burst {
    /// What the policy decided for a burst's connections, counted by each connection's latest record: its verdict, and
    /// for a pass whether a scope allowed it (policy-engine §1 and §2).
    ///
    /// A flowing line takes in a pass, a note and a connection nothing decided on (`Line.flowing`), so its row's word
    /// (`VerdictWord`) is read from these counts, never guessed from the kind of actor. A held line has its word from
    /// its hold, made stricter by a connection stopped since (`stopped`); a stopped line has its word from its line.
    /// The counts add up to `connections`.
    struct Decisions: Sendable, Equatable {
        /// Connections passed because the destination is in the actor's scope (`ReasonCode.inScope`).
        public let passedInScope: Int

        /// Connections passed for any other reason, or for none that was given: no scope, a grant, a rule, Watch.
        public let passedOtherwise: Int

        /// Connections noted: allowed, and added to the review queue.
        public let noted: Int

        /// Connections whose latest record holds them. In a held line, the line's own hold, which its outcome says
        /// more of; in a flowing line, only a hold verdict with no facts of a hold (`ConnectionActivity.hold` is
        /// `nil`), which a line does not hold by.
        public let held: Int

        /// Connections whose latest record stops them: in a held line, a connection stopped after it was held, such
        /// as one the person let through and the policy stopped at its next look (policy-engine §5 and §7).
        public let stopped: Int

        /// Connections nothing decided on: no filter ran (`ConnectionActivity.verdict` is `nil`), or they are another
        /// account's, for which the person's policy decides nothing.
        public let notDecided: Int

        /// Makes the counts. Only the grouper does: a burst has no public initializer either.
        init(passedInScope: Int, passedOtherwise: Int, noted: Int, held: Int, stopped: Int, notDecided: Int) {
            self.passedInScope = passedInScope
            self.passedOtherwise = passedOtherwise
            self.noted = noted
            self.held = held
            self.stopped = stopped
            self.notDecided = notDecided
        }
    }
}

extension ConnectionActivity {
    /// Whether what the record says was decided is a decision of the person's policy, which a line may tell. Never for
    /// another account's connection: it is there to be seen, no stop follows from it (`../decisions.md` #62 a), and a
    /// verdict its record carries is one nobody made for it. The grouper reads it as nothing decided, so its line flows
    /// and no word, lead or notice made from a burst can say it was allowed, held or stopped. What is made from a
    /// record beside its burst asks this too, as the inspector's Held for does.
    var isDecidedForPerson: Bool {
        subject.account == .person
    }
}

extension Burst {
    /// One connection's decision, as its latest record gives it.
    enum Decision: Sendable, Equatable {
        case passedInScope
        case passedOtherwise
        case noted
        case held
        case stopped
        case notDecided

        /// The decision a record gives: for another account's connection, that nothing was decided, whatever verdict it
        /// carries (`ConnectionActivity.isDecidedForPerson`).
        init(_ record: ConnectionActivity) {
            self = record.isDecidedForPerson
                ? Self(verdict: record.verdict, reason: record.reason)
                : .notDecided
        }

        /// The decision a verdict and its reason give.
        init(verdict: Verdict?, reason: ReasonCode?) {
            switch verdict {
            case nil: self = .notDecided
            case .pass: self = reason == .inScope ? .passedInScope : .passedOtherwise
            case .note: self = .noted
            case .hold: self = .held
            case .stop: self = .stopped
            }
        }
    }
}

extension BurstTally {
    /// How many connections have each decision, kept so that a connection can be added and taken out again.
    struct Decisions: Equatable, Sendable {
        var passedInScope = 0
        var passedOtherwise = 0
        var noted = 0
        var held = 0
        var stopped = 0
        var notDecided = 0

        mutating func count(_ decision: Burst.Decision, _ step: Int) {
            switch decision {
            case .passedInScope: passedInScope += step
            case .passedOtherwise: passedOtherwise += step
            case .noted: noted += step
            case .held: held += step
            case .stopped: stopped += step
            case .notDecided: notDecided += step
            }
        }

        var value: Burst.Decisions {
            Burst.Decisions(
                passedInScope: passedInScope,
                passedOtherwise: passedOtherwise,
                noted: noted,
                held: held,
                stopped: stopped,
                notDecided: notDecided
            )
        }
    }
}
