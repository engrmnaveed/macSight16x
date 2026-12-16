// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// One actor as the store keeps it: its key, what it is, and the name it reads by when no registry entry names it.
///
/// The store mints the actor's `ActorID` the first time it meets the key, and every connection of the actor names that
/// one row, so every record of an actor reads with the same name and kind.
public struct FlowActor: Sendable, Hashable {
    /// Who the actor is.
    public let key: ActorKey

    /// What the actor is.
    public let kind: ActorKind

    /// The name it reads by when no registry entry names it: an app's folder or a program's file, as observed, or a
    /// registry agent's name as the registry gave it when the actor was written. `nil` for macOS and for an actor
    /// nothing is known about, and when there is none to give.
    public let fallbackName: ActorFallbackName?

    /// The actor an attribution names. `sessionKind` and `registryName` are what the registry said of a session's
    /// agent at the time of writing, its kind (bot or agent) and its name; both are read only for a session. The store
    /// replaces a registry agent's stored name when the registry later gives another for the same key, so the name
    /// stays one that a registry gave.
    public init(of actor: AttributedActor, sessionKind: SessionKind?, registryName: ObservedString? = nil) {
        let key = ActorKey(of: actor)
        self.key = key
        kind = ActorKind(of: key.kind, sessionKind: sessionKind)
        fallbackName = if key.kind == .registryAgent {
            registryName.map { ActorFallbackName(text: $0, isTruncated: $0.isTruncated) }
        } else {
            ActorFallbackName.of(actor)
        }
    }

    /// Reads a stored actor, or refuses a kind that does not fit the key, or a name on macOS or on an actor nothing is
    /// known about.
    public init(key: ActorKey, kind: ActorKind, fallbackName: ActorFallbackName?) throws(FlowValueRefusal) {
        try Self.check(key: key, kind: kind, fallbackName: fallbackName)
        self.key = key
        self.kind = kind
        self.fallbackName = fallbackName
    }

    private static func check(
        key: ActorKey,
        kind: ActorKind,
        fallbackName: ActorFallbackName?
    ) throws(FlowValueRefusal) {
        let mayHaveName = key.kind != .system && key.kind != .notKnown
        guard kind.fits(key.kind), fallbackName == nil || mayHaveName else { throw .kindDoesNotFitKey }
    }
}

extension FlowActor: RedactedPrinting {
    /// A fixed placeholder. The key's path and the name are never printed.
    public static let placeholder = "<actor>"
}
