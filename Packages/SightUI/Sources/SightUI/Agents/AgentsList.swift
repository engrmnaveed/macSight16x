// SPDX-License-Identifier: Apache-2.0

import Foundation

/// B6: the status line, the card with its Agents and Bots groups, the apps with an agent inside, which no frame draws,
/// and the card of everything else (Apps, macOS), with F3's Very little closing line and its Offline banner (views.md
/// §14.4).
///
/// A group with no row is not drawn, and the Bots group is never drawn empty: where no bot is recognized the page
/// says so in `footnote` (ruling Q23). A possible agent sits last in the Agents group (B6), which `possibleAgents`
/// makes true by construction. A row whose identity an earlier row already has is left out, so a lazy list never
/// holds two rows of one identity.
public struct AgentsList: Sendable, Hashable {
    /// The status line, in `heading`: "2 agents are working. 1 is idle, and 1 bot is always on."
    public let status: String

    /// The agents, in the order they are drawn.
    public let agents: [AgentRow]

    /// The possible agents, drawn after the agents in the same group, with a notice chip and no accent.
    public let possibleAgents: [AgentRow]

    /// The bots, in the order they are drawn.
    public let bots: [AgentRow]

    /// The apps with an agent inside, always in sight, or `nil` for none.
    public let marked: AgentsMarkedApps?

    /// The disclosure rows under the cards, in order: Apps, then macOS.
    public let others: [AgentsGroup]

    /// A line under the cards in `caption` and `ink-3`: F3's "Bots and other agents appear here when they run.", or
    /// the words that no bot is recognized. `nil` draws nothing.
    public let footnote: String?

    /// One line under the cards that says why what is listed may be less than there is (the lead's ruling G3): that
    /// something cannot be seen. The Unavailable card stands in place of the rows only when there is nothing to list;
    /// where rows are listed this is all the page says of it. Its words are the caller's. `nil` draws nothing.
    public let notice: String?

    /// The words for the rows the list does not draw, when it holds more than `AgentsPage.rowsShown` ("and 12 more"):
    /// one line under the card. `nil` where the caller gave none: the view then says how many are not drawn.
    public let rest: String?

    /// Whether this Mac is offline: the banner "This Mac is offline. Vitals keep running." above the list (F3).
    public let isOffline: Bool

    /// Makes a list page. Rows of the wrong kind are left out of their group (an agent among the bots, say), so that
    /// a group's rows are all what the group says.
    public init(
        status: String,
        agents: [AgentRow] = [],
        possibleAgents: [AgentRow] = [],
        bots: [AgentRow] = [],
        marked: AgentsMarkedApps? = nil,
        others: [AgentsGroup] = [],
        footnote: String? = nil,
        notice: String? = nil,
        rest: String? = nil,
        isOffline: Bool = false
    ) {
        var seen = Set<AgentRow.Identity>()
        func kept(_ rows: [AgentRow], kind: AgentRow.Kind) -> [AgentRow] {
            rows.filter { $0.kind == kind && seen.insert($0.id).inserted }
        }
        self.status = status
        self.agents = kept(agents, kind: .agent)
        self.possibleAgents = kept(possibleAgents, kind: .possibleAgent)
        self.bots = kept(bots, kind: .bot)
        self.marked = marked
        self.others = others
        self.footnote = footnote
        self.notice = notice
        self.rest = rest
        self.isOffline = isOffline
    }

    /// Whether there is nothing to list: no agent, possible agent or bot, no app with an agent inside, and no row of
    /// everything else. F3's Empty.
    public var isEmpty: Bool {
        agents.isEmpty && possibleAgents.isEmpty && bots.isEmpty && marked == nil && others.isEmpty
    }

    /// Every row of the card, in the order drawn.
    var rows: [AgentRow] {
        agents + possibleAgents + bots
    }

    /// The rows of the card that are drawn: at most `limit` of them, the agents first, then the possible agents, then
    /// the bots, and how many are left out. A list is bounded as the crowded form is (the lead's ruling G4), so five
    /// hundred rows never build five hundred views.
    struct Bounded: Equatable {
        let agents: [AgentRow]
        let possibleAgents: [AgentRow]
        let bots: [AgentRow]
        let hidden: Int
    }

    func bounded(limit: Int = AgentsPage.rowsShown) -> Bounded {
        let shown = AgentsBounds.shown(
            counts: [agents.count, possibleAgents.count, bots.count], limit: limit, showsAll: false
        )
        return Bounded(
            agents: Array(agents.prefix(shown.counts[0])),
            possibleAgents: Array(possibleAgents.prefix(shown.counts[1])),
            bots: Array(bots.prefix(shown.counts[2])),
            hidden: shown.hidden
        )
    }
}

/// A disclosure row of everything else (B6: "Apps (12)", "macOS"): its title, its one-line summary and, when it has
/// any, the rows it opens in place. A browser's row reads connections where an app's reads services, and the
/// browsers' help line stands above the rows (the owner's ruling of 16 December: nothing kept but counts).
///
/// A group with no entry has no chevron and does nothing: a control with nothing to do is not shown. It draws no stack
/// of app icons (ruling Q1).
public struct AgentsGroup: Sendable, Hashable, Identifiable {
    /// Which of the two rows it is, for its identity and its tile.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Apps: the programs that are neither agents nor bots nor macOS.
        case apps
        /// macOS: the system itself, with its gear.
        case system
    }

    /// An entry of an open group: one app, one line.
    public struct Entry: Sendable, Hashable, Identifiable {
        /// The entry's identity: the number its page gave it, which no other entry of the group has.
        public let id: UInt64

        /// The app's name, from the bundle folder's name (ruling Q2): an observed name.
        public let name: AgentWords

        /// What it did today, in `caption`: "3 services · sent 1.1 MB", or for a browser "8 connections · sent 2.0
        /// MB".
        public let detail: AgentWords

        /// Makes an entry.
        public init(id: UInt64, name: AgentWords, detail: AgentWords) {
            self.id = id
            self.name = name
            self.detail = detail
        }
    }

    /// Which row it is.
    public let kind: Kind

    /// The row's title in `body-strong`: "Apps (12)", "macOS".
    public let title: String

    /// Its one-line summary in `caption`: "5 online now · 9 services · sent 5.2 MB".
    public let summary: String

    /// A line above the entries when the group is open, in `caption` and `ink-3`, or `nil` (the browsers' line).
    public let note: String?

    /// The rows it opens in place, in the order drawn.
    public let entries: [Entry]

    /// The group's identity: which row it is.
    public var id: Kind {
        kind
    }

    /// Makes a group. An entry whose identity an earlier one has is left out.
    public init(kind: Kind, title: String, summary: String, note: String? = nil, entries: [Entry] = []) {
        var seen = Set<UInt64>()
        self.kind = kind
        self.title = title
        self.summary = summary
        self.note = note
        self.entries = entries.filter { seen.insert($0.id).inserted }
    }

    /// Whether the row opens: it has entries to show.
    public var isExpandable: Bool {
        !entries.isEmpty
    }
}
