// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Who is behind a flow, as the evaluator reads it. Never a path or a name.
public enum FlowActor: Sendable, Hashable, Codable {
    /// Whether a recognized session belongs to an agent or a bot.
    public enum AgentKind: String, Sendable, Codable, Hashable, CaseIterable {
        /// Software that acts for a person, in sessions.
        case agent
        /// An agent that runs on its own, unattended.
        case bot
    }

    /// A session of an agent or bot the registry recognized.
    public typealias Session = FlowSession

    /// An agent's or bot's session.
    case session(Session)
    /// An app, by its signature, or with no signature that can name it.
    case app(signature: AppSignature?)
    /// A program that may be an agent, until the person says what it is. It is evaluated as the app it is.
    case possibleAgent(signature: AppSignature?)
    /// macOS, with how much the attribution rests on: only `observed` is taken as macOS without question.
    case system(strength: AttributionStrength)
    /// Only the program is known. Its path is not carried.
    case program
    /// Nothing is known about the process.
    case notKnown
}
