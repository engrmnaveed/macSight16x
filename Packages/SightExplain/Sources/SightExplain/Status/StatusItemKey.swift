// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the menu bar item's spoken label says of the agents and bots that run now (`WordsKey` says how the words are
/// looked up). "1 bot" and "2 bots" are `ActiveRunKey`'s, and two counts are put together by `JoinPhrase.twoNames`,
/// each one key wherever it is shown. What the label starts with is `GlanceStatusText`'s.
///
/// All are proposals, listed in `docs/engineering/views.md` §6.3.
enum StatusItemKey: WordsKey {
    /// "2 agents". Proposal.
    case agents
    /// "1 agent". Proposal.
    case agent
    /// "16x Sight, 2 agents and 1 bot running". Proposal.
    case running
    /// "16x Sight, no agents found": none that Sight recognizes, so it does not say that none runs. Proposal.
    case noneFound
    /// "16x Sight, can't tell which agents are running". Proposal.
    case cannotTell

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .agents:
            LocalizedStringResource("\(first) agents", comment: "A count of agents that run now (2 or more).")
        case .agent:
            LocalizedStringResource("\(first) agent", comment: "One agent that runs now. The argument is 1.")
        case .running:
            LocalizedStringResource(
                "\(first), \(second) running",
                comment: "VoiceOver, the menu bar item. Args: the product, then a count such as '2 agents and 1 bot'."
            )
        case .noneFound:
            LocalizedStringResource(
                "\(first), no agents found",
                comment: "VoiceOver, the menu bar item, while Sight finds no agent or bot. The argument is the product."
            )
        case .cannotTell:
            LocalizedStringResource(
                "\(first), can't tell which agents are running",
                comment: "VoiceOver, the menu bar item, while Sight isn't observing. The argument is the product."
            )
        }
    }
}
