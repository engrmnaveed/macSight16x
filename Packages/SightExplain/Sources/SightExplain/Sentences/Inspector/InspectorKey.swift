// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words the connection inspector says a fact in, where no other key has them (`WordsKey` says how they are looked
/// up). Words from B10 or the copy guide say so; the rest are proposals, listed for the guide in
/// `docs/engineering/views.md` §15.7.
enum InspectorKey: WordsKey {
    // The path diagram.

    /// "name", beneath the host (B10).
    case nameCaption
    /// "address and port", beneath the far end (B10).
    case addressCaption
    /// "PID 48213", beneath the process (B10).
    case pidNumber

    // Who.

    /// "acme-api · started 9:12 AM" (B10).
    case sessionInProject
    /// "Started 9:12 AM", where the project is not known. Proposal.
    case sessionStarted
    /// "← Terminal 611" (B10).
    case parent
    /// "← PID 611", a process above whose name is not known or not shown. Proposal.
    case parentNotNamed
    /// "← launchd 1", for a process nothing else is known above. Proposal.
    case startedByLaunchd
    /// "None", for the first process of all: the copy guide's word where there is nothing, as for Swap used.
    case noParent
    /// "and 4 more", the processes above that are not listed. Proposal.
    case moreParents
    /// "and at least 240 more", the same, where the walk was cut short. Proposal.
    case atLeastMoreParents
    /// "Sight doesn't know what started the last one." Proposal.
    case startOfChainNotKnown

    // Where.

    /// "Connection": the connection itself carried the name (copy guide §5, Name from).
    case nameFromConnection
    /// "DNS answer" (copy guide §5, Name from).
    case nameFromDNSAnswer
    /// "TLS server name" (copy guide §5, Name from).
    case nameFromTLSServerName
    /// "Name hidden" (copy guide §5).
    case nameHidden
    /// "Sight couldn't see which site this connection goes to. It can only show the address." (copy guide §5).
    case nameHiddenWhy
    /// "Sight can't see lookups on this Mac, so it has no name for this address." (copy guide §5).
    case namesNotCoveredWhy
    /// "Name not shown", the host of another account's connection. Proposal (`../decisions.md` #62 a).
    case notShown
    /// "Sight shows another account's connection by its address alone." Proposal.
    case notShownWhy
    /// "New today, 9:40:07 AM": the lead's ruling Q16 on M2-13. Proposal.
    case newOnDay
    /// "New on Dec 9, 9:40:07 AM", on a day before yesterday. Proposal.
    case newOnDate
    /// "for this agent" (B10). With the agent's name, "for Claude Code", it is a proposal (views.md §15.7).
    case forActor
    /// "for this Mac" (B10).
    case forMac
    /// "for this agent and for this Mac" (B10). With the agent's name it is a proposal too.
    case forActorAndMac

    // How much. "0 bytes of 1.2 MB" is `AgentStatusKey.shownOf`'s: one English text has one key.

    /// "The upload never left this Mac." (B10).
    case neverLeft
    /// "It tried to send 1.2 MB." Proposal.
    case triedToSend
    /// "Sight doesn't know how much it tried to send." Proposal.
    case triedToSendNotKnown
    /// "12 seconds so far", while a hold waits. Proposal.
    case heldSoFar
    /// "Less than a second". Proposal (copy guide §7: no length of time is "0 seconds").
    case lessThanASecond
    /// "Sight shows who was talking and how much, never what was said." (B10).
    case closing

    // The summary.

    /// "This connection belongs to another account on this Mac. Sight shows only its address and how much it carried."
    /// Proposal (`../decisions.md` #62 a).
    case anotherAccountSummary
    /// "This connection belongs to another account on this Mac. Sight shows only how much it carried.", the same where
    /// the address is not kept (`../decisions.md` #98). Proposal.
    case anotherAccountNotKeptSummary

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .nameCaption:
            LocalizedStringResource("name", comment: "Inspector (16×), beneath the host in the path diagram.")
        case .addressCaption:
            LocalizedStringResource(
                "address and port",
                comment: "Inspector (16×), beneath the address and port in the path diagram."
            )
        case .pidNumber:
            LocalizedStringResource(
                "PID \(first)",
                comment: "Inspector (16×), beneath the process in the path diagram. The argument is a number."
            )
        case .sessionInProject:
            LocalizedStringResource(
                "\(first) · started \(second)",
                comment: "Inspector (16×), Session. The arguments are the project and when the session started."
            )
        case .sessionStarted:
            LocalizedStringResource(
                "Started \(first)",
                comment: "Inspector (16×), Session, its project not known. The argument is when it started."
            )
        case .parent:
            LocalizedStringResource(
                "\u{2190} \(first) \(second)",
                comment: "Inspector (16×), Parent chain: a process above. The arguments are its name and its number."
            )
        case .parentNotNamed:
            LocalizedStringResource(
                "\u{2190} PID \(first)",
                comment: "Inspector (16×), Parent chain: a process above with no name. The argument is its number."
            )
        case .startedByLaunchd:
            LocalizedStringResource(
                "\u{2190} launchd 1",
                comment: "Inspector (16×), Parent chain: macOS's first process started it. Do not translate launchd."
            )
        case .noParent:
            LocalizedStringResource("None", comment: "Inspector (16×), Parent chain: nothing started this process.")
        case .moreParents:
            LocalizedStringResource(
                "and \(first) more",
                comment: "Inspector (16×), Parent chain: processes above that are not listed. The argument is how many."
            )
        case .atLeastMoreParents:
            LocalizedStringResource(
                "and at least \(first) more",
                comment: "Inspector (16×), Parent chain: processes above that are not listed. The argument is how many."
            )
        case .startOfChainNotKnown:
            LocalizedStringResource(
                "Sight doesn't know what started the last one.",
                comment: "Inspector (16×), under the Parent chain: the chain may go on above the last process listed."
            )
        case .nameFromConnection:
            LocalizedStringResource("Connection", comment: "Inspector (16×), Name from: the connection carried it.")
        case .nameFromDNSAnswer:
            LocalizedStringResource("DNS answer", comment: "Inspector (16×), Name from.")
        case .nameFromTLSServerName:
            LocalizedStringResource("TLS server name", comment: "Inspector (16×), Name from.")
        case .nameHidden:
            LocalizedStringResource("Name hidden", comment: "Inspector (16×), Host: no name could be read.")
        case .nameHiddenWhy:
            LocalizedStringResource(
                "Sight couldn't see which site this connection goes to. It can only show the address.",
                comment: "Inspector (16×), under 'Name hidden'."
            )
        case .namesNotCoveredWhy:
            LocalizedStringResource(
                "Sight can't see lookups on this Mac, so it has no name for this address.",
                comment: "Inspector (16×), under 'Not named yet'; and over a day's destinations when there is one."
            )
        case .notShown:
            LocalizedStringResource("Name not shown", comment: "Inspector (16×), Host of another account's connection.")
        case .notShownWhy:
            LocalizedStringResource(
                "Sight shows another account's connection by its address alone.",
                comment: "Inspector (16×), under 'Name not shown'."
            )
        case .newOnDay:
            LocalizedStringResource(
                "New \(first), \(second)",
                comment: "Inspector (16×), First seen. The arguments are 'today' or 'yesterday' and a clock time."
            )
        case .newOnDate:
            LocalizedStringResource(
                "New on \(first), \(second)",
                comment: "Inspector (16×), First seen. The arguments are a date ('Dec 9') and a clock time."
            )
        case .forActor:
            LocalizedStringResource(
                "for \(first)",
                comment: "Inspector (16×), under First seen: whose first time. 'this agent', or an agent's name."
            )
        case .forMac:
            LocalizedStringResource("for this Mac", comment: "Inspector (16×), under First seen: whose first time.")
        case .forActorAndMac:
            LocalizedStringResource(
                "for \(first) and for this Mac",
                comment: "Inspector (16×), under First seen: whose first time. 'this agent', or an agent's name."
            )
        case .neverLeft:
            LocalizedStringResource(
                "The upload never left this Mac.",
                comment: "Inspector (16×), under Sent: the upload was stopped before any of it was sent."
            )
        case .triedToSend:
            LocalizedStringResource(
                "It tried to send \(first).",
                comment: "Inspector (16×), under Sent of a held connection. The argument is a size."
            )
        case .triedToSendNotKnown:
            LocalizedStringResource(
                "Sight doesn't know how much it tried to send.",
                comment: "Inspector (16×), under Sent of a held connection."
            )
        case .heldSoFar:
            LocalizedStringResource(
                "\(first) so far",
                comment: "Inspector (16×), Held for, while Sight waits for an answer. The argument is a length of time."
            )
        case .lessThanASecond:
            LocalizedStringResource("Less than a second", comment: "Inspector (16×), Held for.")
        case .closing:
            LocalizedStringResource(
                "Sight shows who was talking and how much, never what was said.",
                comment: "Inspector (16×), the last line of How much."
            )
        case .anotherAccountSummary:
            LocalizedStringResource(
                """
                This connection belongs to another account on this Mac. \
                Sight shows only its address and how much it carried.
                """,
                comment: "Inspector (16×), the summary of another account's connection."
            )
        case .anotherAccountNotKeptSummary:
            LocalizedStringResource(
                "This connection belongs to another account on this Mac. Sight shows only how much it carried.",
                comment: "Inspector (16×), the summary of another account's connection whose address is not kept."
            )
        }
    }
}
