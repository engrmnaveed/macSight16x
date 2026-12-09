// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The resolver's answer for one process: who is behind it, how that was reached, and where the walk stopped.
public struct Attribution: Sendable, Codable, Hashable {
    /// The process the answer is about.
    public let process: ProcessKey

    /// Who is behind it.
    public let actor: AttributedActor

    /// How the answer reaches the process.
    public let link: AttributionLink

    /// Why the walk up from the process stopped.
    public let walkEnd: WalkEnd

    /// Makes an attribution.
    public init(process: ProcessKey, actor: AttributedActor, link: AttributionLink, walkEnd: WalkEnd) {
        self.process = process
        self.actor = actor
        self.link = link
        self.walkEnd = walkEnd
    }

    /// How much the answer rests on.
    ///
    /// A session is as strong as its link: what lies above its root does not weaken it. Any other answer is
    /// only observed when the walk reached `launchd`, since a missing ancestor might have been an agent.
    public var strength: AttributionStrength {
        switch actor {
        case .notKnown:
            .none
        case .session:
            link == .remembered ? .remembered : .observed
        case .app, .system, .program:
            walkEnd == .launchd ? .observed : .incomplete
        }
    }

    /// The session's root, if the answer is a session.
    public var session: SessionRoot? {
        if case let .session(root) = actor {
            root
        } else {
            nil
        }
    }
}
