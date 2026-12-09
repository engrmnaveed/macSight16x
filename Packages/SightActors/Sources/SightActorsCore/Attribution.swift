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

    /// What the provider reported about the process responsible for this one.
    public let responsibility: Responsibility

    /// Makes an attribution.
    public init(
        process: ProcessKey,
        actor: AttributedActor,
        link: AttributionLink,
        walkEnd: WalkEnd,
        responsibility: Responsibility
    ) {
        self.process = process
        self.actor = actor
        self.link = link
        self.walkEnd = walkEnd
        self.responsibility = responsibility
    }

    /// How much the answer rests on.
    ///
    /// A session is as strong as its link: what lies above its root does not weaken it. Any other answer is
    /// `incomplete` when `whyIncomplete` gives a reason, and `observed` otherwise.
    public var strength: AttributionStrength {
        switch actor {
        case .notKnown:
            .none
        case .session:
            link == .remembered ? .remembered : .observed
        case .app, .system, .program:
            whyIncomplete == nil ? .observed : .incomplete
        }
    }

    /// Why an answer other than a session is `incomplete`, or `nil` if it is not.
    ///
    /// An app or a program is incomplete when the walk stopped before `launchd`, since a missing ancestor
    /// might have been an agent. macOS is also incomplete unless the provider reports that the process is
    /// responsible for itself: a tool an agent detached would otherwise read as macOS.
    public var whyIncomplete: Incompleteness? {
        switch actor {
        case .notKnown, .session:
            nil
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
