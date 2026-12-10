// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

public extension Subject {
    /// What an attribution rests on, which decides how a sentence may name the subject.
    struct Basis: Sendable, Equatable {
        /// How much the attribution rests on. macOS is named only when it is `observed`.
        public let strength: AttributionStrength

        /// The kind of registry rule that recognized the subject, or `nil` when no registry entry did. An agent
        /// recognized by a path rule keeps its name at 1× and reads "recognized by its location" at 4× (a proposal).
        public let rule: MatchRule?

        /// Whether the root of the subject's session is still running: `nil` for a subject with no session, and
        /// unknown when the process table cannot say. A program that outlives its session never makes its agent the
        /// subject (actors-and-agents §2), and this is what tells them apart.
        public let sessionRootRunning: Observed<Bool>?

        /// Makes a basis. `Subject.init` checks it against the rest of the subject.
        public init(strength: AttributionStrength, rule: MatchRule?, sessionRootRunning: Observed<Bool>?) {
            self.strength = strength
            self.rule = rule
            self.sessionRootRunning = sessionRootRunning
        }
    }
}
