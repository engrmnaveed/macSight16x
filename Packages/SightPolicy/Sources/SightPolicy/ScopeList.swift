// SPDX-License-Identifier: Apache-2.0

/// The three lists of a scope, strictest first: the order they are checked in, so that adding a May reach entry
/// can never make a verdict stricter (ruling L2).
public enum ScopeList: String, Sendable, Codable, Hashable, CaseIterable {
    /// Destinations the actor is stopped from reaching.
    case never
    /// Destinations that are held for the person every time.
    case alwaysAsk
    /// Destinations the actor may reach.
    case mayReach

    /// The verdict an entry of the list gives.
    public var verdict: Verdict {
        switch self {
        case .never: .stop
        case .alwaysAsk: .hold
        case .mayReach: .pass
        }
    }

    /// Whether an entry of the list can loosen a verdict, which decides the names it may match.
    public var effect: EntryEffect {
        switch self {
        case .never, .alwaysAsk: .tightens
        case .mayReach: .loosens
        }
    }
}
