// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the policy reads before an action's own change, so that the action would not do what it says
/// (policy-engine §9). Each is a case the person can be told in words, and most are something they can go and change.
public enum ReviewOverruler: Sendable, Hashable {
    /// A rule the person wrote for this destination. Rules are read before grants and scopes.
    case rule(RuleID)
    /// An earlier list of the actor's own scope: Never, or Always ask.
    case list(ScopeList)
    /// The limits of a session this one was started inside, which hold whatever this one's scope says.
    case enclosingSession(SessionRoot)
    /// Another scope of the same agent. The session's project, or what it was started inside, is not all known, so the
    /// strictest of the agent's scopes holds.
    case otherScope
    /// The mode is Watch, in which only a pause and the person's own Stop rules stop anything.
    case watch
}

/// What a policy says of the verdict an action names, for one flow.
enum ReviewStanding: Equatable {
    /// The flow gets it.
    case inEffect
    /// It does not, and the action's change would not alter that.
    case overruled(ReviewOverruler)
    /// It does not, and nothing in the policy names the destination against it.
    case open
}
