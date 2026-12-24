// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One agent or bot that is active now, as Glance draws it (A3 §3): who it is, its project beside the name, and what it
/// is doing under them.
///
/// Every observed name is an `AgentWords`, drawn from the places of its names and heard from its plain reading. A
/// possible agent has no row: it is one of the programs of the line for what else is online (`GlanceOnline`).
///
/// Printing one shows its identifier, never its words.
public struct GlanceActorRow: Sendable, Hashable, Identifiable {
    /// What the row is, which its tile says.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Software that acts for a person: the accent and a four-point spark badge.
        case agent
        /// An agent that runs on its own: the accent and a loop badge.
        case bot
    }

    /// What VoiceOver hears of the button that opens the row and closes it. It names the agent, and the project where
    /// two rows have one name, so that two buttons are told apart.
    public struct Disclosure: Sendable, Hashable {
        /// "Show what Claude Code is talking to".
        public let show: AgentWords

        /// "Hide what Claude Code is talking to".
        public let hide: AgentWords

        /// Makes the button's words.
        public init(show: AgentWords, hide: AgentWords) {
            self.show = show
            self.hide = hide
        }
    }

    /// The row's identity: the session or the bot behind it, as in the Agents list.
    public let id: AgentRow.Identity

    /// What the row is.
    public let kind: Kind

    /// "Claude Code".
    public let name: AgentWords

    /// The project, beside the name, or `nil` for a bot and for an agent in none.
    public let project: AgentWords?

    /// What it is doing now: "Talking to Anthropic", "Idle 22 min", "Always on · 19 days".
    public let line: AgentWords?

    /// The words of the button that opens the row to the places it reached, or `nil` for a row that does not open.
    public let opens: Disclosure?

    /// Makes a row.
    public init(
        id: AgentRow.Identity,
        kind: Kind,
        name: AgentWords,
        project: AgentWords? = nil,
        line: AgentWords? = nil,
        opens: Disclosure? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.project = project
        self.line = line
        self.opens = opens
    }
}

extension GlanceActorRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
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
