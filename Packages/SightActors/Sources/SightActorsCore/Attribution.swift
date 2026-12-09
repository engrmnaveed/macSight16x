// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The resolver's answer for one process: who is behind it, how that was reached, and where the walk stopped.
public struct Attribution: Sendable, Codable, Hashable {
    /// The process the answer is about.
    public let process: ProcessKey

    /// Who is behind it.
    public let actor: AttributedActor

    /// The sessions the answer's session was started inside, when the answer is a session, else `nil`.
    public let enclosing: SessionChain?

    /// How the answer reaches the process.
    public let link: AttributionLink

    /// Why the walk the answer rests on stopped: the walk up from the process, or, for a session found
    /// through the responsible process, the walk up from that one.
    public let walkEnd: WalkEnd

    /// What the provider reported about the process responsible for this one.
    public let responsibility: Responsibility

    /// Makes an attribution.
    public init(
        process: ProcessKey,
        actor: AttributedActor,
        enclosing: SessionChain?,
        link: AttributionLink,
        walkEnd: WalkEnd,
        responsibility: Responsibility
    ) {
        self.process = process
        self.actor = actor
        self.enclosing = enclosing
        self.link = link
        self.walkEnd = walkEnd
        self.responsibility = responsibility
    }

    /// How much the answer rests on.
    ///
    /// A session that rests on a remembered link is `remembered`. Otherwise every answer is `incomplete` when
    /// `whyIncomplete` gives a reason, and `observed` when it does not.
    public var strength: AttributionStrength {
        switch actor {
        case .notKnown:
            .none
        case .session where link == .remembered:
            .remembered
        case .session, .app, .system, .program:
            whyIncomplete == nil ? .observed : .incomplete
        }
    }

    /// Why the answer is `incomplete`, or `nil` if it is not.
    ///
    /// A session is incomplete when it was found by a walk cut short with nothing remembered at its top, and
    /// does not rest on a remembered link: an ancestor past the cut might have put it in another session.
    /// What lies above a session's root otherwise does not weaken it. An app or a program is incomplete when
    /// the walk stopped before `launchd`, since a missing ancestor might have been an agent. macOS is also
    /// incomplete unless the provider reports that the process is responsible for itself: a tool an agent
    /// detached would otherwise read as macOS.
    public var whyIncomplete: Incompleteness? {
        switch actor {
        case .notKnown:
            nil
        case .session:
            link != .remembered && walkEnd == .depthLimit ? .walkStopped(walkEnd) : nil
        case .app, .program:
            walkEnd == .launchd ? nil : .walkStopped(walkEnd)
        case .system:
            if walkEnd != .launchd {
                .walkStopped(walkEnd)
            } else if responsibility != .itself {
                .mayHaveBeenDetached(responsibility)
            } else {
                nil
            }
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
