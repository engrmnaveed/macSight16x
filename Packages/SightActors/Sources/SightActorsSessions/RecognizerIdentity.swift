// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Which agents a recognizer recognizes: the registry file, and the programs the person's answers add to what it
/// recognizes or take from it.
///
/// When it changes, the engine takes it as a change of registry file, whichever of the two it was. Only
/// `RegistryIdentity` says which file was accepted. Whether an agent is an agent or a bot is not in it: a program
/// that was recognized before and is recognized after may be called the other of the two, and nothing was missed.
public struct RecognizerIdentity: Sendable, Hashable {
    /// The registry file.
    public let registry: RegistryIdentity

    /// The programs recognized because the person called them an agent or a bot. One the file starts sessions from by
    /// its signature is left out: it is recognized either way.
    public let added: Set<ProgramSignature>

    /// The programs not recognized because the person called them just an app. One the file could start no session
    /// from is left out: it is not recognized either way.
    public let removed: Set<ProgramSignature>

    /// Makes the identity of a recognizer that reads this file and has these programs added and removed, by default
    /// none.
    public init(
        registry: RegistryIdentity,
        added: Set<ProgramSignature> = [],
        removed: Set<ProgramSignature> = []
    ) {
        self.registry = registry
        self.added = added
        self.removed = removed
    }
}
