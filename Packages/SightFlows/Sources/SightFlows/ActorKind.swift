// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions

/// What an actor is, as the store keeps it on the actor's row: the copy guide's kinds (§2) and the cases attribution
/// falls back to.
public enum ActorKind: Sendable, Hashable, CaseIterable, FlowCoded {
    /// A program a person uses.
    case app
    /// Software that acts for a person, in sessions.
    case agent
    /// An agent that runs on its own, unattended.
    case bot
    /// macOS itself.
    case system
    /// A program that may be an agent, until the person says what it is (ACT-5). The rule from an attribution never
    /// gives it; it is set on an app's or a program's actor later.
    case possibleAgent
    /// Only the program is known.
    case program
    /// Nothing is known about it.
    case notKnown

    /// 0 app, 1 agent, 2 bot, 3 macOS, 4 possible agent, 5 program, 6 not known.
    public var code: Int64 {
        switch self {
        case .app: 0
        case .agent: 1
        case .bot: 2
        case .system: 3
        case .possibleAgent: 4
        case .program: 5
        case .notKnown: 6
        }
    }

    /// The kind of the actor a key names. A registry agent is a bot only when the registry says so (`../decisions.md`
    /// #60 f): `sessionKind` is what it said of the session's agent, and `nil`, nothing, reads as an agent. It is read
    /// only for a registry agent.
    public init(of key: ActorKey.Kind, sessionKind: SessionKind?) {
        switch key {
        case .registryAgent: self = sessionKind == .bot ? .bot : .agent
        case .appBundle: self = .app
        case .programPath: self = .program
        case .system: self = .system
        case .notKnown: self = .notKnown
        }
    }

    /// Whether an actor of this kind can have a key of `key`'s kind: what the rule gives, and a possible agent for an
    /// app or a program.
    public func fits(_ key: ActorKey.Kind) -> Bool {
        switch key {
        case .registryAgent: self == .agent || self == .bot
        case .appBundle: self == .app || self == .possibleAgent
        case .programPath: self == .program || self == .possibleAgent
        case .system: self == .system
        case .notKnown: self == .notKnown
        }
    }
}
