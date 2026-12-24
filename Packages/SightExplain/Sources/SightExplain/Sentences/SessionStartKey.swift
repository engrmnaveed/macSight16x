// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a session's start, one key for each form (`WordsKey` says how they are looked up). Which form a day
/// takes goes by its verb (`ConnectionVerb`).
enum SessionStartKey: WordsKey {
    /// "Claude Code started working in acme-api." (copy guide §3, Session start).
    case startedWorkingIn
    /// "Claude Code started working." Proposal: no project is known.
    case startedWorking
    /// "Started working in acme-api" (B4's row).
    case startedWorkingInRow
    /// "Started working". Proposal: B4's row with no project known.
    case startedWorkingRow
    /// "Claude Code started in acme-api." Proposal: on a day no source of which counts what a connection carries.
    case startedIn
    /// "Claude Code started." Proposal: on such a day, no project known.
    case started
    /// "Started in acme-api". Proposal: B4's row on such a day.
    case startedInRow
    /// "Started". Proposal: B4's row on such a day, no project known.
    case startedRow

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
        case .startedIn:
            LocalizedStringResource(
                "\(first) started in \(second).",
                comment: "An agent's session started, and no more is known (1×). Args: the agent, its project."
            )
        case .started:
            LocalizedStringResource(
                "\(first) started.",
                comment: "An agent's session started, its project not known, and no more is known (1×). Arg: the agent."
            )
        case .startedInRow:
            LocalizedStringResource(
                "Started in \(first)",
                comment: "A session start, no more known, in a row beside the agent's name (4×). Arg: the project."
            )
        case .startedRow:
            LocalizedStringResource(
                "Started",
                comment: "A session start, its project and more not known, in a row beside the agent's name (4×)."
            )
        }
    }
}
