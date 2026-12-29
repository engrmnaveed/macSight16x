// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One row of the Agents list (B6) or one compact row of its crowded form (F3, Very much), as the view draws it: who it
/// is, the lines under the name, and the cells that are drawn only when the page gives them a value (views.md §14.4).
///
/// Every observed name (the actor's, a program's, a project's) is an `AgentWords`, drawn from the places of its names
/// and spoken from its plain reading. The sentences are made once, off the main actor, by `SightPresentation` from
/// `SightExplain`'s words; the view only draws what it is given and counts nothing into words. A figure not known is
/// left out of the words, never shown as zero, and a cell with no value is not drawn at all, leaving no gap.
///
/// A possible agent is never called an agent: it has no accent, no state, no session words, no scope and no sparkline,
/// and `init` keeps none of them (rule 3 of the plan's §4). Another account's programs have no row (decision #62).
///
/// Printing one shows its identifier, never its words.
public struct AgentRow: Sendable, Hashable, Identifiable {
    /// A row's identity while the list is shown: the session or bot behind it, which no other row has. Opaque here:
    /// `SightUI` knows no session, and the page that made the rows maps an identity back to what it stands for.
    public struct Identity: Sendable, Hashable, Comparable, CustomStringConvertible {
        /// The number that identifies the row.
        public let rawValue: UInt64

        /// Makes an identifier.
        public init(_ rawValue: UInt64) {
            self.rawValue = rawValue
        }

        public static func < (lhs: Identity, rhs: Identity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var description: String {
            "agent row \(rawValue)"
        }
    }

    /// What a row is, which its tile and its cells say.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Software that acts for a person: the accent and a four-point spark badge.
        case agent
        /// An agent that runs on its own: the accent and a loop badge.
        case bot
        /// A program that may be an agent, until the person says what it is: a neutral tile, a notice chip, no accent.
        case possibleAgent
    }

    /// The row's identity.
    public let id: Identity

    /// What the row is.
    public let kind: Kind

    /// The actor's name, or for a possible agent the program's.
    public let name: AgentWords

    /// The line under the name: "Working for 50 min", "Idle 22 min · active 1 h 35 min today", "Always on · 19 days",
    /// "Last active 03:10"; for a possible agent, what Sight saw ("Talks to a model provider and runs other tools.").
    public let state: AgentWords?

    /// Where the session works, in the cell's first line: its project, and the app it runs inside where that is known
    /// ("acme-api · Inside Terminal"). A bot has none.
    public let project: AgentWords?

    /// Today's totals: "14 services, 2 new · sent 3.4 MB". With no project it takes the cell's first line.
    public let totals: AgentWords?

    /// Why the totals count connections and no places, for a session that Sight treats as a browser: "Sight treats
    /// Example Browser as a browser and doesn't keep what it's connected to."
    public let unkept: AgentWords?

    /// The shortest form of what was sent, "sent 3.4 MB", for the crowded form's compact rows.
    public let sent: AgentWords?

    /// What makes it reachable from another device: "Reachable from your network", with a warning triangle drawn
    /// before it. The one cell of the list that carries a colour, with its glyph and its words (rule 9).
    public let exposure: AgentWords?

    /// The scope's name and second line, drawn as a column of its own only when the page gives one.
    public let scope: AgentScope?

    /// The line of its recent activity, drawn as a column of its own only when the page gives one.
    public let trend: AgentTrend?

    /// Makes a row. A possible agent keeps only its name and its caption: its project, totals and why they count no
    /// places, exposure, scope and trend are not kept, since it has no session, no scope and no accent, and says only
    /// what was observed.
    public init(
        id: Identity,
        kind: Kind,
        name: AgentWords,
        state: AgentWords? = nil,
        project: AgentWords? = nil,
        totals: AgentWords? = nil,
        unkept: AgentWords? = nil,
        sent: AgentWords? = nil,
        exposure: AgentWords? = nil,
        scope: AgentScope? = nil,
        trend: AgentTrend? = nil
    ) {
        let isPossible = kind == .possibleAgent
        self.id = id
        self.kind = kind
        self.name = name
        self.state = state
        self.project = isPossible ? nil : project
        self.totals = isPossible ? nil : totals
        self.unkept = isPossible ? nil : unkept
        self.sent = isPossible ? nil : sent
        self.exposure = isPossible ? nil : exposure
        self.scope = isPossible ? nil : scope
        self.trend = isPossible ? nil : trend
    }

    /// The lines of the middle cell, top to bottom: the project, then the totals, then why they count no places, then
    /// the exposure, those the row has. With no project the totals take the first line. A frame draws two at most.
    var middle: [Middle] {
        var lines: [Middle] = []
        if let project {
            lines.append(.project(project))
        }
        if let totals {
            lines.append(.totals(totals, isFirst: project == nil))
        }
        if let unkept {
            lines.append(.unkept(unkept))
        }
        if let exposure {
            lines.append(.exposure(exposure))
        }
        return lines
    }

    /// A line of the middle cell and how it is set.
    enum Middle: Hashable {
        /// The project with the app the session runs inside: the first line, `body` and `ink`, on one line cut at its
        /// end, so that the app is cut before the project.
        case project(AgentWords)
        /// The totals, figures: `body` and `ink` when they take the first line, `caption` and `ink-2` under a project.
        /// They wrap onto a second line where they do not fit, and are never cut (the lead's ruling G6).
        case totals(AgentWords, isFirst: Bool)
        /// Why the totals count no places: a sentence in `caption` and `ink-2`, wrapped like the totals.
        case unkept(AgentWords)
        /// The exposure line: a warning triangle in `warn`, then its words in `caption`, `ink`, wrapped like the
        /// totals.
        case exposure(AgentWords)

        var words: AgentWords {
            switch self {
            case let .project(words), let .totals(words, _), let .unkept(words), let .exposure(words): words
            }
        }
    }
}

extension AgentRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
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

/// A scope's name over its second line, in a column of its own at the row's trailing side ("Coding agent scope",
/// "11 services allowed"). Drawn only when the page gives one: a scope's words wait on M3-04 (ruling Q12).
public struct AgentScope: Sendable, Hashable {
    /// The scope's name, `body`.
    public let name: AgentWords

    /// Its second line, `caption`.
    public let line: AgentWords

    /// Makes a scope cell.
    public init(name: AgentWords, line: AgentWords) {
        self.name = name
        self.line = line
    }
}

/// A line of recent activity as heights from 0 to 1, evenly spaced, oldest first, drawn as a sparkline in a column of
/// its own only when the page gives one. What it plots is the owner's question (ruling Q14), so nothing gives one yet.
///
/// A line needs two points at least and every height known and from 0 to 1: a value that cannot be right is refused,
/// never clamped, and nothing is drawn where there is no data.
public struct AgentTrend: Sendable, Hashable {
    /// The heights, 0 at the bottom and 1 at the top, oldest first.
    public let heights: [Double]

    /// Makes a trend, or `nil` for fewer than two points or a height that is not finite or not from 0 to 1.
    public init?(heights: [Double]) {
        guard heights.count >= 2, heights.allSatisfy({ $0.isFinite && (0 ... 1).contains($0) }) else { return nil }
        self.heights = heights
    }
}
