// SPDX-License-Identifier: Apache-2.0

/// What the Agents list says in place of its rows (F3), each with a heading and the lines under it.
///
/// The frame's Unavailable state gives the wrong reason for sessions, which come from the process stream and the
/// registry and need nothing from network visibility (the lead's ruling Q7 on M2-12): its words are kept only for
/// finding possible agents, which needs the names of model providers. The offline banner is the one every view shares,
/// and the loading state has no words.
public enum AgentsNotice: Sendable, Hashable, CaseIterable {
    /// No agent or bot has run (F3, Empty).
    case empty
    /// Sight reads no sessions yet: before the app is given a source of them (Q7).
    case notVisibleYet
    /// The list of agents and bots could not be read, so Sight recognizes none (Q7; decision #49 f and g).
    case registryRefused
    /// Possible agents cannot be found while network visibility is off (F3, Unavailable; Q7).
    case possibleAgentsNeedNetworkVisibility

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
        case .possibleAgentsNeedNetworkVisibility: Sentence(body: AgentsNoticeKey.findsAgentsByTheirProviders.text())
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
