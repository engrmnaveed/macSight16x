// SPDX-License-Identifier: Apache-2.0

/// One agent or bot that runs, as the Now page draws it (B1): who it is with its project and how long it has run beside
/// the name, what it is doing, and what it reached.
///
/// Every observed name is an `AgentWords`, drawn from the places of its names and heard from its plain reading. A row
/// opens nothing, so it is no button. Printing one shows its identifier, never its words.
public struct NowActorRow: Sendable, Hashable, Identifiable {
    /// The row's identity: the session or the bot behind it, as in the Agents list.
    public let id: AgentRow.Identity

    /// What the row is, which its tile says.
    public let kind: GlanceActorRow.Kind

    /// "Claude Code".
    public let name: AgentWords

    /// Where it works, beside the name: "acme-api"; `nil` for a bot.
    public let project: AgentWords?

    /// How long it has run, after the project: "50 min", and "at least 50 min" where Sight saw only part of it; for a
    /// bot its state, "Always on · 19 days".
    ///
    /// It comes apart from the project because it is never cut, and the project can be: a length without its "at
    /// least", or without its hours, is another length. It holds no observed name, so nobody else chooses how long it
    /// is.
    public let length: String?

    /// What it is doing, as a sentence: "Talking to Anthropic.", "Running."
    public let line: AgentWords?

    /// What it reached: "14 services, 2 new", "At least 5 addresses".
    public let places: AgentWords?

    /// Makes a row.
    public init(
        id: AgentRow.Identity,
        kind: GlanceActorRow.Kind,
        name: AgentWords,
        project: AgentWords? = nil,
        length: String? = nil,
        line: AgentWords? = nil,
        places: AgentWords? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.project = project
        self.length = length
        self.line = line
        self.places = places
    }
}

extension NowActorRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The identifier only. The words are never printed.
    public var description: String {
        id.description
    }

    /// The identifier only. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a row does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
