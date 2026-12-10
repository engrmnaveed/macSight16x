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
    public struct Session: Sendable, Hashable, Codable {
        /// The session.
        public var root: SessionRoot

        /// Whether it is an agent's or a bot's.
        public var kind: AgentKind

        /// The sessions it was started inside, outermost first.
        public var chain: SessionChain

        /// The project it works in, if known.
        public var project: Observed<ProjectID>

        /// Makes a session as the evaluator reads it, refusing one whose agent key, or the key of any session it was
        /// started inside, is not of the registry's form.
        public init(
            root: SessionRoot,
            kind: AgentKind,
            chain: SessionChain,
            project: Observed<ProjectID>
        ) throws(ModelRefusal) {
            try PolicyText.check(root.agent)
            for outer in chain.sessions {
                try PolicyText.check(outer.agent)
            }
            self.root = root
            self.kind = kind
            self.chain = chain
            self.project = project
        }

        private enum CodingKeys: String, CodingKey {
            case root
            case kind
            case chain
            case project
        }

        /// Decodes a session and checks its agent keys again.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(
                root: container.decode(SessionRoot.self, forKey: .root),
                kind: container.decode(AgentKind.self, forKey: .kind),
                chain: container.decode(SessionChain.self, forKey: .chain),
                project: container.decode(Observed<ProjectID>.self, forKey: .project)
            )
        }
    }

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
