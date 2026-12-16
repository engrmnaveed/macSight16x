// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of each template, one key for each form (`WordsKey` says how they are looked up).
enum SentenceKey: WordsKey {
    /// "Claude Code started working in acme-api." (copy guide §3, Session start).
    case startedWorkingIn
    /// "Claude Code started working." Proposal: no project is known.
    case startedWorking
    /// "Started working in acme-api" (B4's row).
    case startedWorkingInRow
    /// "Started working". Proposal: B4's row with no project known.
    case startedWorkingRow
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

    // swiftlint:disable:next function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .startedWorkingIn:
            LocalizedStringResource(
                "\(first) started working in \(second).",
                comment: "An agent's session started (1×). The first argument is the agent, the second its project."
            )
        case .startedWorking:
            LocalizedStringResource(
                "\(first) started working.",
                comment: "An agent's session started and its project is not known (1×). The argument is the agent."
            )
        case .startedWorkingInRow:
            LocalizedStringResource(
                "Started working in \(first)",
                comment: "A session start in a row beside the agent's name (4×). The argument is the project."
            )
        case .startedWorkingRow:
            LocalizedStringResource(
                "Started working",
                comment: "A session start in a row beside the agent's name, its project not known (4×)."
            )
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
