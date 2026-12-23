// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A classic rule the person wrote (SCP-10): whose flows, which destination, and the verdict.
///
/// Rules are applied in `precedence` order, never in the order the person listed them, which is kept for display
/// only: so moving a rule in the list never changes an answer (ruling L2).
public struct Rule: Sendable, Hashable, Codable {
    /// The order rules are applied in: the narrower subject first, then the narrower destination, then the stricter
    /// verdict, then the identifier's bytes, so that no two rules tie.
    public struct Precedence: Sendable, Hashable, Comparable {
        /// The subject's specificity, narrowest first.
        public let subject: Int
        /// The destination's specificity, narrowest first.
        public let destination: Int
        /// Three less the verdict's rank, so the stricter verdict comes first.
        public let leniency: Int
        /// The identifier in text, upper-case hexadecimal of fixed width, so text order is byte order.
        public let identifier: String

        /// Whether one rule is applied before another.
        public static func < (lhs: Precedence, rhs: Precedence) -> Bool {
            (lhs.subject, lhs.destination, lhs.leniency) < (rhs.subject, rhs.destination, rhs.leniency)
                || (lhs.subject, lhs.destination, lhs.leniency) == (rhs.subject, rhs.destination, rhs.leniency)
                && lhs.identifier.utf8.lexicographicallyPrecedes(rhs.identifier.utf8)
        }
    }

    /// Identifies the rule.
    public var id: RuleID

    /// Whose flows it covers.
    public var subject: RuleSubject

    /// The destination, ports and direction it covers.
    public var destination: ScopeEntry

    /// The verdict it gives.
    public var verdict: Verdict

    /// Makes a rule.
    public init(id: RuleID, subject: RuleSubject, destination: ScopeEntry, verdict: Verdict) {
        self.id = id
        self.subject = subject
        self.destination = destination
        self.verdict = verdict
    }

    /// Whether the rule lets a flow through or tightens, which decides what it may match on. Only a rule that passes
    /// loosens. One that notes tightens, as one that holds or stops does: it may match on a claimed name or a fact that
    /// is not known, and is then only a floor, so it never stands in place of what the scope would hold or stop.
    public var effect: EntryEffect {
        EntryEffect(verdict)
    }

    /// How a match of the rule's destination with a flow's may be used, or `nil` if it does not match in a way that
    /// counts. The rule's subject names the agent whose model provider and connected services are meant.
    public func use(for destination: FlowDestination, expansion: some TargetExpansion) -> MatchUse? {
        self.destination.use(for: destination, verdict: verdict, agent: subject.agent, expansion: expansion)
    }

    /// Where the rule stands in the order rules are applied in.
    public var precedence: Precedence {
        Precedence(
            subject: subject.specificity,
            destination: destination.target.specificity,
            leniency: Verdict.stop.rank - verdict.rank,
            identifier: id.rawValue.uuidString
        )
    }
}
