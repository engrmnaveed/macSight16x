// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of each template, one key for each form (`WordsKey` says how they are looked up).
enum SentenceKey: WordsKey {
    /// "Claude Code is talking to Anthropic." (copy guide §3, Ongoing).
    case isTalkingTo
    /// "Talking to Anthropic" (B4's row).
    case talkingToRow
    /// "Stopped 1 connection from Claude Code." (copy guide §4, Stopped).
    case stoppedConnection
    /// "Stopped 2 connections from Claude Code." Proposal: the plural.
    case stoppedConnections
    /// "Claude Code read your AWS credentials file." (copy guide §3, Sensitive read).
    case readThing
    /// "Read your AWS credentials file" (B4's row).
    case readThingRow

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .isTalkingTo:
            LocalizedStringResource(
                "\(first) is talking to \(second).",
                comment: "An actor has a connection open now (1×). The arguments are the actor and the service."
            )
        case .talkingToRow:
            LocalizedStringResource(
                "Talking to \(first)",
                comment: "An open connection in a row beside the actor's name (4×). The argument is the service."
            )
        case .stoppedConnection:
            LocalizedStringResource(
                "Stopped \(first) connection from \(second).",
                comment: "Status sentence: Sight stopped one connection. The arguments are the count (1) and the actor."
            )
        case .stoppedConnections:
            LocalizedStringResource(
                "Stopped \(first) connections from \(second).",
                comment: "Status sentence: Sight stopped connections. The arguments are the count and the actor."
            )
        case .readThing:
            LocalizedStringResource(
                "\(first) read \(second).",
                comment: "An agent read something kept secret (1×). Args: the agent, the kind of thing it read."
            )
        case .readThingRow:
            LocalizedStringResource(
                "Read \(first)",
                comment: "A sensitive read in a row beside the agent's name (4×). The argument is the kind of thing."
            )
        }
    }
}
