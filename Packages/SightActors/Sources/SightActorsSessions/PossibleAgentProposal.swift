// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// A program the rule proposes as a possible agent, with what the proposal rests on (`PossibleAgentRule`).
///
/// Only the rule makes one. It says what was observed and what Sight could know the program by, and offers no answer:
/// what a person may say of it is for the words (C5). An answer is kept by `signature`, and by nothing else.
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

    /// What Sight could know the program by, with the signature where that is it: the one value behind `knownBy` and
    /// `signature`, so that a program is never said to be known by a signature that is not there.
    enum Identity: Sendable, Hashable {
        case signature(ProgramSignature)
        case sharedInterpreter
        case noTrustedSignature

        /// What a program could be known by.
        init(of candidate: ObservedProcess) {
            if let signature = ProgramSignature(of: candidate) {
                self = .signature(signature)
            } else if case let .known(path) = candidate.executablePath, ScriptRunner(programAt: path) != nil {
                self = .sharedInterpreter
            } else {
                self = .noTrustedSignature
            }
        }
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

    /// What Sight could know it by, with the signature.
    let identity: Identity

    /// What Sight could know it by.
    public var knownBy: KnownBy {
        switch identity {
        case .signature: .signature
        case .sharedInterpreter: .sharedInterpreter
        case .noTrustedSignature: .noTrustedSignature
        }
    }

    /// What the person's answer would be kept by, or `nil` if there is nothing: exactly when `knownBy` is not
    /// `signature`, and then no answer is kept.
    public var signature: ProgramSignature? {
        guard case let .signature(signature) = identity else { return nil }
        return signature
    }

    /// The model providers it reached itself, each once, in the order of their first contacts. At least one.
    public let providers: [Provider]

    /// The programs it started, each once, in the order they were first seen, at most `PossibleAgentRule.toolsKept`.
    /// At least one.
    public let tools: [Tool]

    /// How many more programs it started than `tools` holds.
    public let toolsLeftOut: Int
}
