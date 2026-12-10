// SPDX-License-Identifier: Apache-2.0

public extension Subject {
    /// What an actor is, as the copy guide names kinds (§2): app, agent, bot and system, with the cases attribution
    /// can fall back to when it recognizes none of them.
    enum Kind: Sendable, Hashable, CaseIterable {
        /// A program a person uses.
        case app
        /// Software that acts for a person, in sessions.
        case agent
        /// An agent that runs on its own, unattended.
        case bot
        /// macOS itself.
        case system
        /// A program that may be an agent, until the person says what it is. It is named by its program.
        case possibleAgent
        /// Only the program is known.
        case program
        /// Nothing is known about it.
        case notKnown
    }
}
