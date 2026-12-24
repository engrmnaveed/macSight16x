// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of one session's page (B7; `WordsKey` says how they are looked up): its ledger's rows and fold, and what
/// stands beside its timeline. "sent 8.0 KB" and "received 6.2 MB" are `SummaryKey`'s, "14 services, 2 new" is
/// `AgentRowKey`'s, "Not kept" is `RowKey`'s and "Yesterday at 9:12 AM" is `WhenPhrase.dayAtTime`, each one key
/// wherever it is shown.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §14.9.
enum SessionKey: WordsKey {
    // MARK: A row of the ledger

    /// "Sight couldn't keep the addresses of 3 connections.": beside "Not kept". The destinations card says it of such
    /// a place without a count (`LedgerKey.placeNotKept`). Proposal.
    case placesNotKept
    /// "Sight couldn't keep the address of 1 connection." Proposal.
    case placeNotKept
    /// "on a local network": beside a link-local address, as the sentence for one has it
    /// (`ConnectionPhrase.addressOnLocalNetwork`). It never says whose. Proposal.
    case onLocalNetwork
    /// "on a private network": beside a private address (`ConnectionPhrase.addressOnPrivateNetwork`). Proposal.
    case onPrivateNetwork
    /// "nothing was sent" (B7).
    case nothingSent
    /// "nothing was sent yet": while a connection is open. Proposal.
    case nothingSentYet
    /// "nothing was sent or received": of a place whose larger amount is shown. Proposal.
    case nothingMoved
    /// "not known": an amount. Proposal.
    case amountNotKnown

    // MARK: The rows out of sight

    /// "6 more, all in scope." (B7).
    case moreInScope
    /// "1 more, in scope." Proposal.
    case oneMoreInScope
    /// "6 more.": where they are not all in scope. Proposal.
    case more

    // MARK: Beside a title or a lane

    /// "14 services, grouped by what they are" (B7).
    case grouped
    /// "212 commands" (B7).
    case commands
    /// "1 command". Proposal.
    case command
    /// "3 sensitive reads". Proposal.
    case sensitiveReads
    /// "1 sensitive read" (B7).
    case sensitiveRead
    /// "09:12 to now". Part of B7's "09:12 to now · drag to select a range and filter everything below".
    case toNow
    /// "09:12 to 10:02". Proposal: the page stands as it was last read, so nothing on it says "now".
    case toTime

    // MARK: A lane that was not watched

    /// "Commands aren't being watched." Proposal.
    case commandsNotWatched
    /// "Connections aren't being watched." Proposal.
    case connectionsNotWatched
    /// "Sight isn't watching files.", the first of the copy guide's two sentences (§5). The second waits for file
    /// insights to be there to turn on. Part of "Sight isn't watching files. Turn on file insights to see when agents
    /// read your keys."
    case filesNotWatched

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .placesNotKept:
            LocalizedStringResource(
                "Sight couldn't keep the addresses of \(first) connections.",
                comment: "Beside 'Not kept', in an agent's session. The argument is a count (2 or more)."
            )
        case .placeNotKept:
            LocalizedStringResource(
                "Sight couldn't keep the address of \(first) connection.",
                comment: "Beside 'Not kept', in an agent's session. The argument is 1, or 'at least 1'."
            )
        case .onLocalNetwork:
            LocalizedStringResource(
                "on a local network",
                comment: "Beside a link-local address in an agent's destinations. It may be this Mac's own."
            )
        case .onPrivateNetwork:
            LocalizedStringResource(
                "on a private network",
                comment: "Beside a private address in an agent's destinations. The network may be a VPN's."
            )
        case .nothingSent:
            LocalizedStringResource("nothing was sent", comment: "Beside a destination: this Mac sent it no data.")
        case .nothingSentYet:
            LocalizedStringResource(
                "nothing was sent yet",
                comment: "Beside a destination with an open connection: this Mac has sent it no data so far."
            )
        case .nothingMoved:
            LocalizedStringResource(
                "nothing was sent or received",
                comment: "Beside a destination: no data moved either way."
            )
        case .amountNotKnown:
            LocalizedStringResource("not known", comment: "Beside a destination: how much data moved isn't known.")
        case .moreInScope:
            LocalizedStringResource(
                "\(first) more, all in scope.",
                comment: "Under an agent's destinations, beside 'Show all 14'. The argument is a count (2 or more)."
            )
        case .oneMoreInScope:
            LocalizedStringResource(
                "\(first) more, in scope.",
                comment: "Under an agent's destinations, beside 'Show all 9'. The argument is 1."
            )
        case .more:
            LocalizedStringResource(
                "\(first) more.",
                comment: "Under an agent's destinations, beside 'Show all 14'. The argument is a count."
            )
        case .grouped:
            LocalizedStringResource(
                "\(first), grouped by what they are",
                comment: "Beside 'Talked to'. The argument is such as '14 services'."
            )
        case .commands:
            LocalizedStringResource("\(first) commands", comment: "How many commands an agent ran (2 or more).")
        case .command:
            LocalizedStringResource("\(first) command", comment: "How many commands an agent ran. The argument is 1.")
        case .sensitiveReads:
            LocalizedStringResource(
                "\(first) sensitive reads",
                comment: "How many times an agent read a file such as a key (2 or more)."
            )
        case .sensitiveRead:
            LocalizedStringResource(
                "\(first) sensitive read",
                comment: "How many times an agent read a file such as a key. The argument is 1."
            )
        case .toNow:
            LocalizedStringResource(
                "\(first) to now",
                comment: "The time a timeline shows. The argument is such as '9:12 AM' or 'Dec 9 at 9:12 AM'."
            )
        case .toTime:
            LocalizedStringResource(
                "\(first) to \(second)",
                comment: "The time a timeline shows. The arguments are such as '9:12 AM' and '10:02 AM'."
            )
        case .commandsNotWatched:
            LocalizedStringResource(
                "Commands aren't being watched.",
                comment: "In place of a timeline's lane: Sight can't see which commands ran."
            )
        case .connectionsNotWatched:
            LocalizedStringResource(
                "Connections aren't being watched.",
                comment: "In place of a timeline's lane: Sight can't see connections."
            )
        case .filesNotWatched:
            LocalizedStringResource(
                "Sight isn't watching files.",
                comment: "In place of a timeline's lane: Sight can't see which files were read."
            )
        }
    }
}
