// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of one session's page (B7) for what Sight could and could not see of it: a page that stands as it was last
/// read, and a session with no connection or no command (`WordsKey` says how they are looked up). `SessionKey` has the
/// rest of the page's, and `LedgerNotes` the lines for names and amounts that no source sees.
///
/// All of them are proposals, listed in `docs/engineering/views.md` §14.9.
enum SessionSeenKey: WordsKey {
    // MARK: A page that could not be read again

    /// "Sight couldn't read this session again. This is how it was at 10:02.": under the header, since it is about the
    /// whole page. Proposal.
    case notReadAgain
    /// "Sight couldn't read this session again.": where the time cannot be shown. Proposal.
    case notReadAgainAlone
    /// "Working for 50 min, as of 10:02": the state beside the name. Proposal.
    case stateAsOf

    // MARK: No connection

    /// "No connections yet.": Sight would have seen one. Proposal.
    case noConnections
    /// "No connections yet today.": the same of a session that began before today. Proposal.
    case noConnectionsToday
    /// "Sight hasn't seen any connections.": there may have been some. Proposal.
    case noneSeen
    /// "Sight hasn't seen any connections today.": the same of a session that began before today. Proposal.
    case noneSeenToday

    // MARK: No command

    /// "Sight hasn't seen any commands.": there may have been some. Proposal.
    case noCommandsSeen
    /// "Sight hasn't seen any commands today.": the same of a session that began before today. Proposal.
    case noCommandsSeenToday

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .notReadAgain:
            LocalizedStringResource(
                "Sight couldn't read this session again. This is how it was \(first).",
                comment: "Over an agent's session. The argument is such as 'at 10:02' or 'yesterday at 23:58'."
            )
        case .notReadAgainAlone:
            LocalizedStringResource("Sight couldn't read this session again.", comment: "Over an agent's session.")
        case .stateAsOf:
            LocalizedStringResource(
                "\(first), as of \(second)",
                comment: "Beside an agent's name. The arguments are such as 'Working for 50 min' and '10:02'."
            )
        case .noConnections, .noConnectionsToday, .noneSeen, .noneSeenToday:
            noConnection
        case .noCommandsSeen:
            LocalizedStringResource("Sight hasn't seen any commands.", comment: "In place of an agent's commands.")
        case .noCommandsSeenToday:
            LocalizedStringResource(
                "Sight hasn't seen any commands today.",
                comment: "In place of an agent's commands."
            )
        }
    }

    /// The words of a session with no connection.
    private var noConnection: LocalizedStringResource {
        let comment: StaticString = "In place of an agent's destinations."
        return switch self {
        case .noConnections:
            LocalizedStringResource("No connections yet.", comment: comment)
        case .noConnectionsToday:
            LocalizedStringResource("No connections yet today.", comment: comment)
        case .noneSeenToday:
            LocalizedStringResource("Sight hasn't seen any connections today.", comment: comment)
        default:
            LocalizedStringResource("Sight hasn't seen any connections.", comment: comment)
        }
    }
}
