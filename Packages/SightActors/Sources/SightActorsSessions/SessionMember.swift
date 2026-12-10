// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// One process attributed to a session, as far as the end of the session is concerned.
public struct SessionMember: Sendable, Hashable, Codable {
    /// What a member runs, compared with the agent the session is of.
    public enum Role: String, Sendable, Hashable, Codable, CaseIterable {
        /// The recognizer names the session's agent for this process, by either kind of rule.
        case runsTheAgent
        /// Any other program: a tool the agent ran, a server it left behind, a shell.
        case runsSomethingElse
    }

    /// The process.
    public let process: ProcessKey

    /// What it runs.
    public let role: Role

    /// Whether the table holds it and has not seen it exit.
    public let isRunning: Bool

    /// Makes a member from what the table and the recognizer say about a process.
    public init(process: ProcessKey, role: Role, isRunning: Bool) {
        self.process = process
        self.role = role
        self.isRunning = isRunning
    }
}

public extension SessionMember.Role {
    /// The role of a process in `session`, from what the recognizer said about it: it runs the agent exactly when the
    /// match names the session's agent, whichever kind of rule found it. The keys are compared byte for byte, as a
    /// session root compares them: Swift's `==` on text calls canonically equivalent keys equal, and a key that only
    /// reads like the session's agent must not keep its session open.
    init(match: AgentMatch?, in session: SessionRoot) {
        guard let match, match.agent.rawValue.utf8.elementsEqual(session.agent.rawValue.utf8) else {
            self = .runsSomethingElse
            return
        }
        self = .runsTheAgent
    }
}
