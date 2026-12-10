// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// A session of an agent or bot the registry recognized. Its properties are constants, so the agent keys it holds
/// are the ones its initializer checked.
public struct FlowSession: Sendable, Hashable, Codable {
    /// The session.
    public let root: SessionRoot

    /// Whether it is an agent's or a bot's.
    public let kind: FlowActor.AgentKind

    /// The sessions it was started inside, outermost first.
    public let chain: SessionChain

    /// The project it works in, if known.
    public let project: Observed<ProjectID>

    /// Makes a session as the evaluator reads it, refusing one whose agent key, or the key of any session it was
    /// started inside, is not of the registry's form.
    public init(
        root: SessionRoot,
        kind: FlowActor.AgentKind,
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
            kind: container.decode(FlowActor.AgentKind.self, forKey: .kind),
            chain: container.decode(SessionChain.self, forKey: .chain),
            project: container.decode(Observed<ProjectID>.self, forKey: .project)
        )
    }
}
