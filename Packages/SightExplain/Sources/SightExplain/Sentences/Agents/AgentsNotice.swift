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
    /// the list when recognized agents are listed, in place of the rows when there is nothing to list.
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

    /// The notices a page shows, and where, of `notices`, those that apply (the lead's ruling K2 on the check): with
    /// nothing to list, only the one that claims least stands in place of the rows; with rows listed, each that may
    /// stand under them does, in the same order.
    ///
    /// The order, least claim first: "Agents aren't visible yet." (Sight reads nothing yet), the refused registry's
    /// notice (Sight recognizes none), the network notice (possible agents need network visibility), "No agents found."
    /// So "Agents aren't visible yet." is never joined by the network notice, which would imply that recognized agents
    /// would then appear, and with network visibility off and nothing listed the network notice stands alone, as F3's
    /// Unavailable frame draws it.
    ///
    /// `listsRows` says whether the page lists any agent's, bot's or possible agent's row. The Apps and macOS rows do
    /// not count, so a page with apps online and no agent says "No agents found." in place of the agents' rows, as F3's
    /// Empty frame draws it.
    public static func shown(_ notices: Set<AgentsNotice>, listsRows: Bool) -> [Shown] {
        let applying = byLeastClaim.filter(notices.contains)
        guard listsRows else {
            return applying.first.map { [Shown(notice: $0, placement: .inPlaceOfRows)] } ?? []
        }
        return applying.compactMap { notice in
            notice.placement(listsRows: true).map { Shown(notice: notice, placement: $0) }
        }
    }

    /// The notices in the order of what each claims, least first (`shown(_:listsRows:)`).
    static let byLeastClaim: [AgentsNotice] = [
        .notVisibleYet, .registryRefused, .possibleAgentsNeedNetworkVisibility, .empty,
    ]

    /// Where a notice stands on the page.
    public enum Placement: Sendable, Hashable, CaseIterable {
        /// In place of the rows: the page has nothing to list.
        case inPlaceOfRows
        /// A line under the rows the page lists.
        case underTheRows
    }

    /// Where the notice alone would stand on a page that lists an agent's, a bot's or a possible agent's row
    /// (`listsRows`; the Apps and macOS rows do not count) or lists none, or `nil` where it is not said: "No agents
    /// found." and "Agents aren't visible yet." only on a page with nothing to list, the others in place of the rows
    /// there and under them otherwise. When several apply, `shown(_:listsRows:)` says which are shown.
    public func placement(listsRows: Bool) -> Placement? {
        switch (self, listsRows) {
        case (_, false): .inPlaceOfRows
        case (.empty, true), (.notVisibleYet, true): nil
        case (.registryRefused, true), (.possibleAgentsNeedNetworkVisibility, true): .underTheRows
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
