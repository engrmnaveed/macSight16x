// SPDX-License-Identifier: Apache-2.0

import Foundation

// The identities that more than one package passes around (architecture §8 and §9).
// Process and connection identities belong to the provider seam in SightActors and SightNet.

/// Identifies an actor: an app, agent, bot or the system.
public struct ActorID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as an actor identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies one session of an agent's work, from start to end.
public struct SessionID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a session identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies a destination: a service or address something on this Mac talked to.
public struct DestinationID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a destination identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies an actor's scope: the list of services it may reach.
public struct ScopeID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a scope identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies a rule the person or a scope set.
public struct RuleID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a rule identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies one event in the timeline.
public struct EventID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as an event identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// Identifies one recording of packets.
public struct CaptureID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a capture identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
