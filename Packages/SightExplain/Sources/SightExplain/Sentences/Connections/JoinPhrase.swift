// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that join names in a connection's sentence, services named together and the tool beside an actor, and
/// the parts of a session's summary (`WordsKey` says how they are looked up).
///
/// Words from a frame say so; the rest are proposals, listed for the guide.
enum JoinPhrase: WordsKey {
    /// "Gmail and Telegram": two services in one line. Proposal, after the guide's 03:10 row. Also two parts of a
    /// session's summary ("talked to 14 services (2 new) and sent 3.4 MB").
    case twoNames
    /// "Gmail, Telegram, and Slack": three, with the series comma of the guide's session summary. Proposal. Also three
    /// parts of a summary.
    case threeNames
    /// "talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands": the four parts of a
    /// session's summary (copy guide §3, Session summary).
    case fourParts
    /// "Gmail, Telegram, and 3 other services": more than three. Proposal.
    case namesAndOthers
    /// "Claude Code, Codex, OpenClaw, and 25 more": on the row of a closed hour, three programs of those in it, and how
    /// many more there are. Proposal.
    case threeNamesAndMore
    /// "Claude Code, through curl,": the actor and the one tool behind its connections, at 16× (B10).
    case throughTool
    /// "sync-helper, in another account on this Mac,": the actor of another account's connection, whose sentence says
    /// whose it is (`../decisions.md` #62 a). The lead's words, for the guide.
    case inAnotherAccount
    /// "sync-helper, in another account on this Mac, through curl,": the same with the one tool behind its connections,
    /// at 16×. Proposal.
    case inAnotherAccountThroughTool
    /// "a program left over from Claude Code's session (node)": an actor phrase and the one tool behind its
    /// connections.
    /// Proposal (plan part 5).
    case withTool

    func resource(_ first: String, _ second: String, _ third: String, _ fourth: String) -> LocalizedStringResource {
        switch self {
        case .twoNames:
            LocalizedStringResource("\(first) and \(second)", comment: "Two services, or two parts, in one sentence.")
        case .threeNames:
            LocalizedStringResource(
                "\(first), \(second), and \(third)",
                comment: "Three services, or three parts, in one sentence."
            )
        case .fourParts:
            LocalizedStringResource(
                "\(first), \(second), \(third), and \(fourth)",
                comment: "Four parts of a session's summary in one sentence, such as 'sent 3.4 MB'."
            )
        case .namesAndOthers:
            LocalizedStringResource(
                "\(first), \(second), and \(third) other services",
                comment: "Two services named and a count of the rest (at least 2) in one sentence."
            )
        case .threeNamesAndMore:
            LocalizedStringResource(
                "\(first), \(second), \(third), and \(fourth) more",
                comment: "Who was online in an hour, on its own row. Args: three programs, how many more (at least 1)."
            )
        case .throughTool:
            LocalizedStringResource(
                "\(first), through \(second),",
                comment: "Who did something and the program it used, before the verb. Args: the actor, the program."
            )
        case .inAnotherAccount:
            LocalizedStringResource(
                "\(first), in another account on this Mac,",
                comment: "Who did something, a program that runs as another user of this Mac, before the verb."
            )
        case .inAnotherAccountThroughTool:
            LocalizedStringResource(
                "\(first), in another account on this Mac, through \(second),",
                comment: "Who did something as another user of this Mac, and the program it used, before the verb."
            )
        case .withTool:
            LocalizedStringResource(
                "\(first) (\(second))",
                comment: "Who did something, then the program it used in brackets. Args: the actor, the program."
            )
        }
    }
}

extension JoinPhrase {
    /// Up to four parts in one list, with the series comma: "A", "A and B", "A, B, and C", "A, B, C, and D"; `nil` for
    /// none or more than four.
    static func list(_ parts: [String]) -> String? {
        switch parts.count {
        case 1: parts[0]
        case 2: twoNames.text(parts[0], parts[1])
        case 3: threeNames.text(parts[0], parts[1], parts[2])
        case 4: fourParts.text(parts[0], parts[1], parts[2], parts[3])
        default: nil
        }
    }
}
