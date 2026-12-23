// SPDX-License-Identifier: Apache-2.0

/// The kind of reason a flow was held for. It is part of what binds a hold, so that a prompt never asks about one kind
/// and answers for another, and so that every flow on a hold is offered the same choices.
enum HoldKind: Sendable, Hashable {
    /// A rule the person wrote.
    case rule
    /// The scope's Always ask list.
    case alwaysAsk
    /// An enclosing session's limits.
    case outerSession
    /// The score, a setting, or an address that is not known, which leaves nothing to score: in each the person had not
    /// asked to be asked about this destination.
    case judged

    /// Reads the kind of a reason.
    init(_ reason: ReasonCode) {
        self = switch reason {
        case .rule: .rule
        case .alwaysAsk: .alwaysAsk
        case .outerSession: .outerSession
        case .inScopeNew, .scored, .onNewFloor, .noScope, .destinationNotKnown: .judged
        // None of these holds a flow.
        case .pausedActor, .pausedAllAgents, .grant, .watch, .inScope, .never, .lockdown, .otherAccount: .judged
        }
    }

    /// Whether the person asked to be asked, by a rule or an Always ask entry. An enclosing session's limits may be
    /// either, and the reason does not say which, so they count as asked for: the stricter reading.
    var isAskedFor: Bool {
        switch self {
        case .rule, .alwaysAsk, .outerSession: true
        case .judged: false
        }
    }
}
