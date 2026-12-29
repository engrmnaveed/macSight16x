// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Whose a connection of the lab is. Each owner has a port of its own on the lab's server, so the port a record names
/// says who made the connection, whatever the record says of that.
enum LabOwner: String, Sendable, Hashable, CaseIterable {
    /// The first session of agent one.
    case first
    /// A second session of the same agent, beside it.
    case beside
    /// A session of agent two, started by the first session's agent.
    case inside
    /// A child of a third session of agent one, which goes on after its agent has quit.
    case outlived
    /// The last of a chain of children below the agent of the session beside, longer than one walk of the resolver.
    case deep
    /// A program that no registry knows, started by nobody's agent.
    case program
    /// A listed browser, started by nobody's agent.
    case browser

    /// Whether the fork watch looks at the shells it starts: those of a session whose agent runs.
    var isWatched: Bool {
        switch self {
        case .first, .beside, .inside, .deep: true
        case .outlived, .program, .browser: false
        }
    }

    /// Whether it opens connections itself through a long-lived child, or as one.
    static let lasting: [LabOwner] = [.first, .beside, .inside, .outlived, .deep, .program]

    /// Those whose shells the fork watch looks at.
    static let watched = allCases.filter(\.isWatched)
}

/// What stopped the lab before it could say anything of the sampler. The texts are the lab's own.
enum LabFailure: Error, Sendable, Hashable {
    /// Something the lab needs could not be made.
    case notMade(String)
    /// Something did not come within the time that ends a hang.
    case notInTime(String)
}
