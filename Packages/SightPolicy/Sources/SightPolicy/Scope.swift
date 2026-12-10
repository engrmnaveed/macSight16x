// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The destinations one actor may reach, for one project or by default (SCP-2, SCP-3, policy-engine §3).
///
/// An agent may have one scope per project and a default scope for every other project; any other actor has only a
/// default scope. The compiler refuses a policy that breaks this or gives one actor and project two scopes.
public struct Scope: Sendable, Hashable, Codable {
    /// Identifies the scope.
    public var id: ScopeID

    /// The actor it belongs to.
    public var owner: ActorRef

    /// The project it is for, or `nil` for the actor's default scope.
    public var project: ProjectID?

    /// Destinations the actor may reach.
    public var mayReach: [ScopeEntry]

    /// Destinations held for the person every time.
    public var alwaysAsk: [ScopeEntry]

    /// Destinations the actor is stopped from reaching.
    public var never: [ScopeEntry]

    /// What to do with a destination outside the scope.
    public var onNew: OnNew

    /// The preset the scope was made from.
    public var preset: PresetKey

    /// Makes a scope.
    public init(
        id: ScopeID,
        owner: ActorRef,
        project: ProjectID?,
        mayReach: [ScopeEntry],
        alwaysAsk: [ScopeEntry],
        never: [ScopeEntry],
        onNew: OnNew,
        preset: PresetKey
    ) {
        self.id = id
        self.owner = owner
        self.project = project
        self.mayReach = mayReach
        self.alwaysAsk = alwaysAsk
        self.never = never
        self.onNew = onNew
        self.preset = preset
    }

    /// The entries of one list.
    public func entries(_ list: ScopeList) -> [ScopeEntry] {
        switch list {
        case .never: never
        case .alwaysAsk: alwaysAsk
        case .mayReach: mayReach
        }
    }

    /// How one list may be used for the destination: `decides` if any of its entries decides, else `floor` if any is
    /// a floor, else `nil`. The owner's agent key names the model provider and connected services its entries mean.
    public func use(_ list: ScopeList, for destination: FlowDestination, expansion: some TargetExpansion) -> MatchUse? {
        var best: MatchUse?
        for entry in entries(list) {
            switch entry.use(for: destination, verdict: list.verdict, agent: owner.agent, expansion: expansion) {
            case .decides: return .decides
            case .floor: best = .floor
            case nil: break
            }
        }
        return best
    }
}
