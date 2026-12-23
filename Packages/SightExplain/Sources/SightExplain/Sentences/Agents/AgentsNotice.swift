// SPDX-License-Identifier: Apache-2.0

/// What the Agents list says of its state (F3), each with a heading and the lines under it, and where it stands.
///
/// The frame's Unavailable state gives the wrong reason for sessions, which come from the process stream and the
/// registry and need nothing from network visibility (the lead's ruling Q7 on M2-12): its heading and caption are kept
/// only for finding possible agents, which needs the names of model providers, and its detail says so (the lead's
/// re-ruling of Q7, F3 on the review). A notice stands in place of the rows only when the page has nothing to list.
/// The page maker gives `shown(_:listsRows:)` the notices that apply and whether it lists an agent's, a bot's or a
/// possible agent's row, and shows what it returns, where it says (ruling K2 on the check). The offline banner is the
/// one every view shares, and the loading state has no words.
public enum AgentsNotice: Sendable, Hashable, CaseIterable {
    /// No agent or bot has run (F3, Empty): only on a page with nothing to list.
    case empty
    /// Sight reads no sessions yet, before the app is given a source of them (Q7): only on a page with nothing to list.
    case notVisibleYet
    /// The list of agents and bots could not be read, so Sight recognizes none (Q7; decision #49 f and g).
    case registryRefused
    /// Possible agents cannot be found while network visibility is off (F3, Unavailable; Q7 re-ruled): a line under
    /// the list when agents are listed, and under "No agents found." when none is (ruling P1 on the list's view).
    case possibleAgentsNeedNetworkVisibility

    /// A notice the page shows, and where.
    public struct Shown: Sendable, Hashable {
        /// The notice.
        public let notice: AgentsNotice
        /// Where it stands.
        public let placement: Placement

        /// Pairs a notice with where it stands.
        public init(notice: AgentsNotice, placement: Placement) {
            self.notice = notice
            self.placement = placement
        }
    }

    /// The notices a page shows, and where, of `notices`, those that apply (the lead's rulings K2 on the check and P1
    /// on the list's view). With rows listed, each that may stand under them does. With nothing to list, only the one
    /// that claims least stands in place of the rows, in this order:
    ///
    /// 1. "Agents aren't visible yet." (Sight reads nothing yet), alone: the network notice beside it would imply that
    ///    recognized agents would then appear.
    /// 2. The refused registry's notice (Sight recognizes none), alone.
    /// 3. "No agents found.", with the network notice under it while network visibility is off: agents can be found and
    ///    none was, and only possible agents cannot (P1). It is said there whether or not `notices` names it.
    ///
    /// `listsRows` says whether the page lists any agent's, bot's or possible agent's row. The Apps and macOS rows do
    /// not count, so a page with apps online and no agent says "No agents found." in place of the agents' rows, as F3's
    /// Empty frame draws it.
    public static func shown(_ notices: Set<AgentsNotice>, listsRows: Bool) -> [Shown] {
        let said: [AgentsNotice] = if listsRows {
            [.registryRefused, .possibleAgentsNeedNetworkVisibility].filter(notices.contains)
        } else if notices.contains(.notVisibleYet) {
            [.notVisibleYet]
        } else if notices.contains(.registryRefused) {
            [.registryRefused]
        } else if notices.contains(.possibleAgentsNeedNetworkVisibility) {
            [.empty, .possibleAgentsNeedNetworkVisibility]
        } else {
            notices.contains(.empty) ? [.empty] : []
        }
        return said.compactMap { notice in
            notice.placement(listsRows: listsRows).map { Shown(notice: notice, placement: $0) }
        }
    }

    /// Where a notice stands on the page.
    public enum Placement: Sendable, Hashable, CaseIterable {
        /// In place of the rows: the page has nothing to list.
        case inPlaceOfRows
        /// A line under the rows the page lists, or under what stands in their place.
        case underTheRows
    }

    /// Where the notice stands on a page that lists an agent's, a bot's or a possible agent's row (`listsRows`; the
    /// Apps and macOS rows do not count) or lists none, or `nil` where it is not said: "No agents found." and "Agents
    /// aren't visible yet." only on a page with nothing to list, the refused registry's in place of the rows there and
    /// under them otherwise, and the network notice always under what the page says of its agents. When several apply,
    /// `shown(_:listsRows:)` says which are shown.
    public func placement(listsRows: Bool) -> Placement? {
        switch self {
        case .empty, .notVisibleYet: listsRows ? nil : .inPlaceOfRows
        case .registryRefused: listsRows ? .underTheRows : .inPlaceOfRows
        case .possibleAgentsNeedNetworkVisibility: .underTheRows
        }
    }

    /// The notice's first line.
    public var heading: Sentence {
        let key: AgentsNoticeKey = switch self {
        case .empty: .noAgentsFound
        case .notVisibleYet: .notVisibleYet
        case .registryRefused: .registryRefused
        case .possibleAgentsNeedNetworkVisibility: .networkVisibilityOff
        }
        return Sentence(body: key.text())
    }

    /// The line under the heading, or `nil`.
    public var detail: Sentence? {
        switch self {
        case .empty: Sentence(body: AgentsNoticeKey.whenYouRunOne.text())
        case .possibleAgentsNeedNetworkVisibility: Sentence(body: AgentsNoticeKey.findsPossibleAgents.text())
        case .notVisibleYet, .registryRefused: nil
        }
    }

    /// A quiet line under the notice, or `nil`.
    public var caption: Sentence? {
        switch self {
        case .possibleAgentsNeedNetworkVisibility: Sentence(body: AgentsNoticeKey.vitalsWithoutIt.text())
        case .empty, .notVisibleYet, .registryRefused: nil
        }
    }
}

public extension Sentence {
    /// What the page says when a read of what it lists did not answer in time: "Sight couldn't read what's running." It
    /// is no `AgentsNotice`, since no reading says it, and it stands alone.
    static var agentsNotRead: Sentence {
        Sentence(body: AgentsNoticeKey.notRead.text())
    }

    /// The line under `agentsNotRead`: "It tries again every minute."
    static var agentsReadAgain: Sentence {
        Sentence(body: AgentsNoticeKey.triesAgain.text())
    }

    /// The line under a short Agents list that says the list is complete (F3, Very little): "Bots and other agents
    /// appear here when they run." Not for a list whose registry names no bot: there `noBotsRecognized` is said.
    static var agentsListComplete: Sentence {
        Sentence(body: AgentsNoticeKey.othersAppearWhenTheyRun.text())
    }

    /// The line in place of an empty Bots group when the list of agents names no bot (a proposal, the lead's ruling Q23
    /// on M2-12): "Sight's list of agents has no bots yet, so it recognizes none."
    static var noBotsRecognized: Sentence {
        Sentence(body: AgentsNoticeKey.noBotsRecognized.text())
    }
}
