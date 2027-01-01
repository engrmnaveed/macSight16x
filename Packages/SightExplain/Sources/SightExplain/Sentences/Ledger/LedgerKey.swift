// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a row of the destinations list (B9), and of the lines beneath an open one (`WordsKey` says how they are
/// looked up). A status is `VerdictWord`'s, a group's name `LedgerGroup`'s, and the words this list shares with the
/// timeline's 4× rows ("This Mac", "Another account on this Mac", "Not kept", "Not named yet", "Not known",
/// "Seen before", "At least 1.2 MB") are `RowKey`'s, one key wherever they are shown. So are "31 connections"
/// (`CountPhrase`), "1 connection" and "Sight doesn't keep what browsers are connected to." (`AgentsListKey`).
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerKey: WordsKey {
    // The Service column.

    /// "Owner not known": a service whose owner the knowledge base does not name (copy guide §5; B9).
    case ownerNotKnown
    /// "An address Sight doesn't recognize. Owner not known.": under a host (B9).
    case hostNotRecognized
    /// "An address Sight doesn't recognize. It has no name.": under an address (B9).
    case addressNotRecognized
    /// "this Mac only". Part of B9's "you · this Mac only".
    case thisMacOnly
    /// "Sight couldn't keep what this was connected to.": under "Not kept", for programs that could not be told from a
    /// browser in time. It names no browser, since none is known to be one. Proposal (`../decisions.md` #98).
    case placeNotKept
    /// "This may be a web page, so Sight doesn't keep what it was connected to." Under "Not kept" (copy guide §5).
    case webPage

    // The Used by column, as VoiceOver and a help tag read it.

    /// "Claude Code, Cursor, and 3 more": more than four; also "and at least 3 more". Proposal.
    case namesAndMore

    // The Data today column.

    /// "120 KB sent": what was sent to a place Sight does not recognize, since the column's other amounts are both
    /// directions together. Proposal, after B9's "Nothing sent".
    case sent
    /// "At least 120 KB sent". Proposal.
    case sentAtLeast
    /// "Nothing sent" (B9).
    case nothingSent
    /// "Nothing sent yet": the same while a connection is open. Proposal.
    case nothingSentYet

    // The First seen column.

    /// "New today, 09:26" (B9).
    case newToday

    // A day shown by program.

    /// "On a local network": beside a link-local address (`LocalNetwork.linkLocal`). Proposal. As the sentences' phrase
    /// does (`ConnectionPhrase.addressOnLocalNetwork`), it says neither "a device" nor "your".
    case onLocalNetwork
    /// "On a private network": beside a private address (`LocalNetwork.privateUse`). Proposal.
    case onPrivateNetwork
    /// "Connected to a program on this Mac: Claude Code, Mail, and 3 more.": the row of what never left this Mac, as
    /// VoiceOver reads it. Proposal, with the sentences' phrase for this Mac's ports
    /// (`ConnectionPhrase.programOnThisMac`). Each was connected to one at least, so it is true however many there
    /// are, whoever opened the connections, and whether one is open now or none is.
    case usersOfThisMac
    /// "Now": a connection is open. The copy guide's word for the moment shown (§8), which no frame has in a cell.
    case now

    // The lines of an open row.

    /// "Port 443" (B9).
    case port
    /// "At least 31 connections". Proposal.
    case connectionsAtLeast
    /// "At least 1 connection". Proposal.
    case connectionAtLeast
    /// "No name": connections to a service that named no host. Proposal.
    case noName
    /// "Other hosts": connections to hosts that were counted and not named. Proposal.
    case otherHosts
    /// "Other addresses": connections to addresses that were counted and not listed. Proposal.
    case otherAddresses

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .ownerNotKnown:
            LocalizedStringResource(
                "Owner not known",
                comment: "Beside a service's name: Sight doesn't know who runs it."
            )
        case .hostNotRecognized:
            LocalizedStringResource(
                "An address Sight doesn't recognize. Owner not known.",
                comment: "Under a host in the destinations list that Sight has no entry for."
            )
        case .addressNotRecognized:
            LocalizedStringResource(
                "An address Sight doesn't recognize. It has no name.",
                comment: "Under an address in the destinations list that no name came with."
            )
        case .thisMacOnly:
            LocalizedStringResource(
                "this Mac only",
                comment: "Beside 'This Mac' in the destinations list: the connection never left this Mac."
            )
        case .placeNotKept:
            LocalizedStringResource(
                "Sight couldn't keep what this was connected to.",
                comment: "Under 'Not kept' in the destinations list: connections of programs not known to be browsers."
            )
        case .webPage:
            LocalizedStringResource(
                "This may be a web page, so Sight doesn't keep what it was connected to.",
                comment: "Under 'Not kept' for the system program that connects for web pages."
            )
        case .namesAndMore:
            LocalizedStringResource(
                "\(first), \(second), and \(third) more",
                comment: "Who used a destination: two names, and how many others used it (at least 3)."
            )
        case .sent:
            LocalizedStringResource(
                "\(first) sent",
                comment: "Data sent to a destination today. The argument is a size."
            )
        case .sentAtLeast:
            LocalizedStringResource(
                "At least \(first) sent",
                comment: "Data sent to a destination today, when some may have been missed. The argument is a size."
            )
        case .nothingSent:
            LocalizedStringResource("Nothing sent", comment: "Data sent to a destination today: none.")
        case .nothingSentYet:
            LocalizedStringResource(
                "Nothing sent yet",
                comment: "Data sent to a destination today: none so far, and a connection is still open."
            )
        case .newToday:
            LocalizedStringResource(
                "New today, \(first)",
                comment: "First seen: a first contact today. The argument is a time, such as 09:26."
            )
        case .onLocalNetwork:
            LocalizedStringResource(
                "On a local network",
                comment: "Beside a link-local address an app was connected to, which may be this Mac's own."
            )
        case .onPrivateNetwork:
            LocalizedStringResource(
                "On a private network",
                comment: "Beside a private address an app was connected to, perhaps a VPN's."
            )
        case .usersOfThisMac:
            LocalizedStringResource(
                "Connected to a program on this Mac: \(first).",
                comment: "Which apps and agents had a connection inside this Mac today. The argument is their names."
            )
        case .now:
            LocalizedStringResource("Now", comment: "When an app was last seen connected: it is connected now.")
        case .port:
            LocalizedStringResource(
                "Port \(first)",
                comment: "The port of an address. The argument is the port's number."
            )
        case .connectionsAtLeast:
            LocalizedStringResource(
                "At least \(first) connections",
                comment: "How many connections an address had today (2 or more), when some may have been missed."
            )
        case .connectionAtLeast:
            LocalizedStringResource(
                "At least \(first) connection",
                comment: "How many connections an address had today: one, and some may have been missed."
            )
        case .noName:
            LocalizedStringResource("No name", comment: "In place of a host: the connections came with no name.")
        case .otherHosts:
            LocalizedStringResource("Other hosts", comment: "Connections to hosts beyond those listed.")
        case .otherAddresses:
            LocalizedStringResource("Other addresses", comment: "Connections to addresses beyond those listed.")
        }
    }
}
