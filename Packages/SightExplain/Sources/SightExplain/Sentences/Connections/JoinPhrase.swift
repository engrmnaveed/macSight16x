// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that join names in a connection's sentence: services named together, and the tool beside an actor
/// (`WordsKey` says how they are looked up).
///
/// Words from a frame say so; the rest are proposals, listed for the guide.
enum JoinPhrase: WordsKey {
    /// "Gmail and Telegram": two services in one line. Proposal, after the guide's 03:10 row.
    case twoNames
    /// "Gmail, Telegram, and Slack": three, with the series comma of the guide's session summary. Proposal.
    case threeNames
    /// "Gmail, Telegram, and 3 other services": more than three. Proposal.
    case namesAndOthers
    /// "Claude Code, through curl,": the actor and the one tool behind its connections, at 16× (B10).
    case throughTool
    /// "a program left over from Claude Code's session (node)": an actor phrase and the one tool behind its
    /// connections.
    /// Proposal (plan part 5).
    case withTool

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .twoNames:
            LocalizedStringResource("\(first) and \(second)", comment: "Two services in one sentence.")
        case .threeNames:
            LocalizedStringResource("\(first), \(second), and \(third)", comment: "Three services in one sentence.")
        case .namesAndOthers:
            LocalizedStringResource(
                "\(first), \(second), and \(third) other services",
                comment: "Two services named and a count of the rest (at least 2) in one sentence."
            )
        case .throughTool:
            LocalizedStringResource(
                "\(first), through \(second),",
                comment: "Who did something and the program it used, before the verb. Args: the actor, the program."
            )
        case .withTool:
            LocalizedStringResource(
                "\(first) (\(second))",
                comment: "Who did something, then the program it used in brackets. Args: the actor, the program."
            )
        }
    }
}
