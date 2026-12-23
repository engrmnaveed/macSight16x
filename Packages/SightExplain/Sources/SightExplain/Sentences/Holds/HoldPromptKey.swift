// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the hold prompt above its choices: the countdown, the program, what was tried, how many flows wait and
/// what is known of the place (C1; `WordsKey` says how they are looked up).
///
/// Words from the copy guide say so; the rest are proposals, listed in `docs/engineering/views.md` §12.11. The first
/// sentence is `HeldKey`'s, or `NeutralKey`'s where it is not known that this Mac opened the connection.
enum HoldPromptKey: WordsKey {
    /// "Stops by itself in 0:24" (copy guide §8).
    case stopsIn
    /// "Goes through by itself in 0:24", for a hold that passes when nobody answers. Proposal.
    case goesThroughIn
    /// "through curl" (copy guide §8, Who).
    case throughTool

    /// "192.168.1.20 tried to connect to OpenClaw.", for a connection the other side opened. Proposal.
    case triedToConnect

    /// "3 connections are waiting." Proposal: no port is known.
    case waiting
    /// "3 connections are waiting, on port 443." Proposal.
    case waitingOnPort
    /// "3 connections are waiting, on ports 443 and 8443." Proposal.
    case waitingOnPorts
    /// "The reasons are the first connection's.", where one of them gives an amount and more than one connection came.
    /// Proposal.
    case firstReasons
    /// "Together these connections tried to send at least 1.2 MB.", where the amount of one may be missing. Proposal.
    case triedAtLeast
    /// "Sight doesn't know how much all of them would send.", where no amount is known. Proposal.
    case amountsNotKnown
    /// "1.2 MB had already been sent." Proposal: what had left on the hold's connections before each was held.
    case alreadySent
    /// "At least 1.2 MB had already been sent.", where other holds share the prompt. Proposal.
    case atLeastAlreadySent
    /// "1 more hold for the same place is waiting. Keep stopped covers it too." Proposal.
    case oneMoreHold
    /// "2 more holds for the same place are waiting. Keep stopped covers them too." Proposal.
    case moreHolds
    /// "curl gave up waiting. Your answer still counts if it tries again." Proposal: every flow of the hold closed.
    case gaveUp

    /// "No app on this Mac other than a browser has contacted it before." (copy guide §8, Where).
    case noContactBefore
    /// "Sight can't see where this goes.", where neither a name nor an address is known. Proposal.
    case placeNotSeen

    /// "At most 24 hours.", in the details: the longest a session's answer lasts (`Grant.longest`). Proposal.
    case atMostADay
    /// "The first connection's.", under the one address the details give where several connections wait. Proposal.
    case firstConnections
    /// "Ports 22, 80, 443, 8080.", in the details, where the line above had no room for them all. Proposal.
    case everyPort

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .stopsIn:
            LocalizedStringResource(
                "Stops by itself in \(first)",
                comment: "On the hold prompt's strip, after 'Held'. The argument is a countdown such as 0:24."
            )
        case .goesThroughIn:
            LocalizedStringResource(
                "Goes through by itself in \(first)",
                comment: "On the hold prompt's strip, after 'Held'. The argument is a countdown such as 0:24."
            )
        case .throughTool:
            LocalizedStringResource(
                "through \(first)",
                comment: "After an agent's name and project: the program that made the connection. Arg: the program."
            )
        case .triedToConnect:
            LocalizedStringResource(
                "\(first) tried to connect to \(second).",
                comment: "A held connection the other side opened. Args: where it came from, the actor."
            )
        case .waiting:
            LocalizedStringResource(
                "\(first) connections are waiting.",
                comment: "Under a held connection's sentence (2 or more). The argument is the count."
            )
        case .waitingOnPort:
            LocalizedStringResource(
                "\(first) connections are waiting, on port \(second).",
                comment: "Under a held connection's sentence. Args: the count (2 or more), a port's number."
            )
        case .waitingOnPorts:
            LocalizedStringResource(
                "\(first) connections are waiting, on ports \(second).",
                comment: "Under a held connection's sentence. Args: the count (2 or more), a list of port numbers."
            )
        case .firstReasons:
            LocalizedStringResource(
                "The reasons are the first connection's.",
                comment: "After a count of held connections: why they were held is known of the first of them only."
            )
        case .triedAtLeast:
            LocalizedStringResource(
                "Together these connections tried to send at least \(first).",
                comment: "Under the held connections' sentence, when one's size may be missing. The argument is a size."
            )
        case .amountsNotKnown:
            LocalizedStringResource(
                "Sight doesn't know how much all of them would send.",
                comment: "After a count of held connections, when the size of one or more is not known."
            )
        case .alreadySent:
            LocalizedStringResource(
                "\(first) had already been sent.",
                comment: "On the hold prompt: what left before the connection was held. The argument is a size."
            )
        case .atLeastAlreadySent:
            LocalizedStringResource(
                "At least \(first) had already been sent.",
                comment: "On the hold prompt: what left before the connections were held. The argument is a size."
            )
        case .oneMoreHold:
            LocalizedStringResource(
                "\(first) more hold for the same place is waiting. Keep stopped covers it too.",
                comment: "On the hold prompt, for exactly one more. 'Keep stopped' is a button. The argument is 1."
            )
        case .moreHolds:
            LocalizedStringResource(
                "\(first) more holds for the same place are waiting. Keep stopped covers them too.",
                comment: "On the hold prompt, for 2 or more. 'Keep stopped' is a button. The argument is the count."
            )
        case .gaveUp:
            LocalizedStringResource(
                "\(first) gave up waiting. Your answer still counts if it tries again.",
                comment: "On the hold prompt, once every held connection closed. The argument is the program."
            )
        case .noContactBefore:
            LocalizedStringResource(
                "No app on this Mac other than a browser has contacted it before.",
                comment: "Under where a held connection goes: a first contact for this Mac."
            )
        case .placeNotSeen:
            LocalizedStringResource(
                "Sight can't see where this goes.",
                comment: "Where a held connection goes, when neither a name nor an address is known."
            )
        case .atMostADay:
            LocalizedStringResource(
                "At most 24 hours.",
                comment: "In the hold prompt's details, about 'Allow for this session': the longest it can last."
            )
        case .firstConnections:
            LocalizedStringResource(
                "The first connection's.",
                comment: "Under an address and port, where several connections wait and only the first's is given."
            )
        case .everyPort:
            LocalizedStringResource(
                "Ports \(first).",
                comment: "In the hold prompt's details. The argument is a list of port numbers (4 or more)."
            )
        }
    }
}
