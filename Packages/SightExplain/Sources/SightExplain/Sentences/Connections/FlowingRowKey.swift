// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The phrase of a flowing line at 4×, beside the actor's name in its row (`WordsKey` says how they are looked up), for
/// a line whose every connection was seen to be opened on this Mac; `NeutralRowKey` has the words for one with a
/// connection that was not. The ongoing form is `SentenceKey.talkingToRow`, made before these.
///
/// Words from B4 or the owner say so; the rest are proposals, listed for the guide.
enum FlowingRowKey: WordsKey {
    /// "Last seen talking to Anthropic 4 min ago". Proposal.
    case lastSeenTalkingTo
    /// "Made first contact". Proposal, after B4's helper row.
    case madeFirstContact
    /// "A tool it ran (npx) made first contact" (B4).
    case toolMadeFirstContact
    /// "A tool it ran (npx) contacted GitHub". Proposal, after B4.
    case toolContacted
    /// "Downloaded 2.1 MB · 1 connection". Proposal: the owner's form with one connection.
    case downloadedConnection
    /// "Downloaded 38 MB · 41 connections" (the owner's words of 10 December 2026, for B4).
    case downloadedConnections
    /// "Sent data to GitHub" (B4).
    case sentDataTo
    /// "Received data from GitHub" (B4).
    case receivedDataFrom
    /// "Exchanged data with GitHub": both directions, the smaller at least a tenth of the larger, whoever opened the
    /// connections. Proposal (the lead's ruling R9 on M2-10).
    case exchangedData
    /// "Made 3 connections to GitHub, nothing sent or received", or "Made a connection" for one. Proposal (ruling R5).
    case madeConnections
    /// "Talked to GitHub". Proposal.
    case talkedTo

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .lastSeenTalkingTo:
            LocalizedStringResource(
                "Last seen talking to \(first) \(second)",
                comment: "Row (4×). An open connection not seen lately. Args: the service, when ('4 min ago')."
            )
        case .madeFirstContact:
            LocalizedStringResource("Made first contact", comment: "Row (4×). A first contact.")
        case .toolMadeFirstContact:
            LocalizedStringResource(
                "A tool it ran (\(first)) made first contact",
                comment: "Row (4×). A first contact by a tool the agent ran. The argument is the tool."
            )
        case .toolContacted:
            LocalizedStringResource(
                "A tool it ran (\(first)) contacted \(second)",
                comment: "Row (4×). A tool the agent ran contacted a service. Args: the tool, the service."
            )
        case .downloadedConnection:
            LocalizedStringResource(
                "Downloaded \(first) · \(second) connection",
                comment: "Row (4×). Downloads from a package registry. Args: a size, the count (1)."
            )
        case .downloadedConnections:
            LocalizedStringResource(
                "Downloaded \(first) · \(second) connections",
                comment: "Row (4×). Downloads from a package registry. Args: a size, the count of connections."
            )
        case .sentDataTo:
            LocalizedStringResource("Sent data to \(first)", comment: "Row (4×). The argument is the service.")
        case .receivedDataFrom:
            LocalizedStringResource("Received data from \(first)", comment: "Row (4×). The argument is the service.")
        case .exchangedData:
            LocalizedStringResource(
                "Exchanged data with \(first)",
                comment: "Row (4×). Data went both ways. The argument is the service."
            )
        case .madeConnections:
            LocalizedStringResource(
                "Made \(first) to \(second), nothing sent or received",
                comment: "Row (4×). Args: 'a connection' or '3 connections', the service."
            )
        case .talkedTo:
            LocalizedStringResource("Talked to \(first)", comment: "Row (4×). The argument is one or more services.")
        }
    }
}
