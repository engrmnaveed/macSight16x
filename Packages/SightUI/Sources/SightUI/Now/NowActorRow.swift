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

    /// What goes with the name: "acme-api · 50 min", "Always on · 19 days".
    public let about: AgentWords?

    /// What it is doing, as a sentence: "Talking to Anthropic.", "Running."
    public let line: AgentWords?

    /// What it reached: "14 services, 2 new", "At least 5 addresses".
    public let places: AgentWords?

    /// Makes a row.
    public init(
        id: AgentRow.Identity,
        kind: GlanceActorRow.Kind,
        name: AgentWords,
        about: AgentWords? = nil,
        line: AgentWords? = nil,
        places: AgentWords? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.about = about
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
