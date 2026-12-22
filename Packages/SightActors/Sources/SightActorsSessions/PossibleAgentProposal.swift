// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// A program the rule proposes as a possible agent, with what the proposal rests on (`PossibleAgentRule`).
///
/// Only the rule makes one. It says what was observed and what Sight could know the program by, and offers no answer:
/// what a person may say of it is for the words (C5), and what an answer is kept by for the store (M2-28).
public struct PossibleAgentProposal: Sendable, Hashable {
    /// What Sight could know the program by, the next time it runs.
    public enum KnownBy: Sendable, Hashable, CaseIterable {
        /// Its signature: anchored to Apple, with a team and a signing identifier.
        case signature
        /// Nothing of its own: it is a shell, an interpreter or a launcher, and all that one runs looks the same.
        case sharedInterpreter
        /// Nothing Sight can trust: no signature says who made it.
        case noTrustedSignature
    }

    /// A model provider it reached.
    public struct Provider: Sendable, Hashable {
        /// The provider.
        public let key: ModelProviderKey
        /// What its first contact rests on.
        public let basis: ModelProviderContact.Basis
    }

    /// A program it started.
    public struct Tool: Sendable, Hashable {
        /// The program's path. Untrusted.
        public let path: ObservedString
        /// Whether it is a shell, an interpreter or a launcher, by its file's name.
        public let runner: ScriptRunner?
    }

    /// The candidate's process.
    public let process: ProcessKey

    /// The program itself (`OwnProgram.actor(of:)`): an app by its bundle or a program by its path. Not the actor the
    /// resolver names, which for a program started in a terminal is the terminal.
    public let program: AttributedActor

    /// What Sight could know it by.
    public let knownBy: KnownBy

    /// The model providers it reached itself, each once, in the order of their first contacts. At least one.
    public let providers: [Provider]

    /// The programs it started, each once, in the order they were first seen, at most `PossibleAgentRule.toolsKept`.
    /// At least one.
    public let tools: [Tool]

    /// How many more programs it started than `tools` holds.
    public let toolsLeftOut: Int
}
