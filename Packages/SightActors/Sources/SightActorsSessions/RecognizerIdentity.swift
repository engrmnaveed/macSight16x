// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Everything a recognizer's answers rest on: the registry file, and what the person said where that changes them.
///
/// When it changes, the engine takes it as a change of registry file, whichever of the two it was. Only
/// `RegistryIdentity` says which file was accepted.
public struct RecognizerIdentity: Sendable, Hashable {
    /// The registry file.
    public let registry: RegistryIdentity

    /// What the person said that makes it recognize something else than the file does. An answer that changes nothing
    /// is left out: "just an app" about a program the file starts no session from, or the kind the file itself gives.
    public let answers: [ProgramSignature: PersonsAnswer]

    /// Makes the identity of a recognizer that reads this file and these answers, by default none.
    public init(registry: RegistryIdentity, answers: [ProgramSignature: PersonsAnswer] = [:]) {
        self.registry = registry
        self.answers = answers
    }
}
