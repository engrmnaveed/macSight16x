// SPDX-License-Identifier: Apache-2.0

/// Everything the person has set about connections: the mode, scopes, rules, grants and pauses. The app holds it;
/// the compiler turns it into the decision table the filter reads.
public struct Policy: Sendable, Hashable, Codable {
    /// Who is paused (policy-engine §7). A pause is keyed on the actor, not on a session, so starting a new session
    /// does not get round it.
    public struct Paused: Sendable, Hashable, Codable {
        /// The actors paused one by one.
        public var actors: [ActorRef]

        /// Whether every confirmed agent and bot is paused.
        public var allAgents: Bool

        /// Makes a pause list.
        public init(actors: [ActorRef], allAgents: Bool) {
            self.actors = actors
            self.allAgents = allAgents
        }

        /// Nobody is paused.
        public static let none = Paused(actors: [], allAgents: false)
    }

    /// Counts the versions of the policy. The decision table carries a generation of its own, which the app raises
    /// with every table it sends, since a table also changes with sessions and history (policy-engine §8.1).
    public var generation: UInt64

    /// The mode.
    public var mode: Mode

    /// Every scope.
    public var scopes: [Scope]

    /// The rules, in the person's order. That order is for display only: rules are applied in `Rule.precedence`
    /// order.
    public var rules: [Rule]

    /// Time-boxed grants.
    public var grants: [Grant]

    /// Who is paused.
    public var paused: Paused

    /// Thresholds and defaults.
    public var settings: PolicySettings

    /// Makes a policy.
    public init(
        generation: UInt64,
        mode: Mode,
        scopes: [Scope],
        rules: [Rule],
        grants: [Grant],
        paused: Paused,
        settings: PolicySettings
    ) {
        self.generation = generation
        self.mode = mode
        self.scopes = scopes
        self.rules = rules
        self.grants = grants
        self.paused = paused
        self.settings = settings
    }

    /// The rules in the order they are applied in.
    public var rulesByPrecedence: [Rule] {
        rules.sorted { $0.precedence < $1.precedence }
    }
}
