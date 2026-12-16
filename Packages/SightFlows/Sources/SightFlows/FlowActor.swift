// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions

/// One actor as the store keeps it: its key, what it is, and the name it reads by when no registry entry names it.
///
/// The store mints the actor's `ActorID` the first time it meets the key, and every connection of the actor names that
/// one row, so every record of an actor reads with the same name and kind.
public struct FlowActor: Sendable, Hashable {
    /// Who the actor is.
    public let key: ActorKey

    /// What the actor is.
    public let kind: ActorKind

    /// The observed name, for an app or a program; `nil` for any other actor, and for a path that names nothing.
    public let fallbackName: ActorFallbackName?

    /// The actor an attribution names. `sessionKind` is what the registry said of a session's agent (bot or agent),
    /// read only for a session.
    public init(of actor: AttributedActor, sessionKind: SessionKind?) {
        let key = ActorKey(of: actor)
        self.key = key
        kind = ActorKind(of: key.kind, sessionKind: sessionKind)
        fallbackName = ActorFallbackName.of(actor)
    }

    /// Reads a stored actor, or refuses a kind that does not fit the key, or a name on a key that has none.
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
        let mayHaveName = key.kind == .appBundle || key.kind == .programPath
        guard kind.fits(key.kind), fallbackName == nil || mayHaveName else { throw .kindDoesNotFitKey }
    }
}

extension FlowActor: RedactedPrinting {
    /// A fixed placeholder. The key's path and the name are never printed.
    public static let placeholder = "<actor>"
}
