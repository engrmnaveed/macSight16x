// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the agents and bots in Glance and in the Now view on a day on which connections are only looked at now
/// and then (`ListedDay.isOfLooks`; `WordsKey` says how they are looked up), in place of `ActiveRunKey`'s that say what
/// an agent is talking to. A look sees that a program runs and that a connection of it is open. It does not see talk,
/// nor which side opened the connection, so nothing here says that an agent connected to a place: it is connected, or
/// was.
///
/// All of them are proposals, listed in `docs/engineering/views.md` §16.1.
enum LookedRunKey: WordsKey {
    /// "Connected to 3 addresses": a row with a connection open at the last look. Proposal.
    case connectedTo

    // MARK: What VoiceOver hears of a row's button

    /// "Show what Claude Code was connected to". Proposal.
    case showConnected
    /// "Show what Claude Code was connected to in acme-api". Proposal.
    case showConnectedIn
    /// "Hide what Claude Code was connected to". Proposal.
    case hideConnected
    /// "Hide what Claude Code was connected to in acme-api". Proposal.
    case hideConnectedIn

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .connectedTo:
            LocalizedStringResource(
                "Connected to \(first)",
                comment: "An agent's line. The argument is where: 'Anthropic', '198.51.100.10' or '3 addresses'."
            )
        case .showConnected:
            LocalizedStringResource(
                "Show what \(first) was connected to",
                comment: "VoiceOver, a button that opens a row. The argument is the agent."
            )
        case .showConnectedIn:
            LocalizedStringResource(
                "Show what \(first) was connected to in \(second)",
                comment: "VoiceOver, a button that opens a row. Args: the agent, then its project."
            )
        case .hideConnected:
            LocalizedStringResource(
                "Hide what \(first) was connected to",
                comment: "VoiceOver, a button that closes a row. The argument is the agent."
            )
        case .hideConnectedIn:
            LocalizedStringResource(
                "Hide what \(first) was connected to in \(second)",
                comment: "VoiceOver, a button that closes a row. Args: the agent, then its project."
            )
        }
    }
}
