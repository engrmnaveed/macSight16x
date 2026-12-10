// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension ConnectionActivity {
    /// The program that made a connection, when it is not the subject's own.
    enum Tool: Sendable, Equatable {
        /// The subject's own program made it. Traffic through an agent's sandbox proxy is this, never "a tool it ran"
        /// (actors-and-agents §2).
        case subjectItself

        /// A program the subject ran made it, named as observed. A tool's name starts at 4× (copy guide §2), but the
        /// helper form of a sentence names it at 1× (§3, Through a helper). It is marked against the reserved names
        /// when a sentence is built.
        case named(ObservedString)

        /// Which program made it is not known, and why.
        case notKnown(UnknownReason)
    }
}
