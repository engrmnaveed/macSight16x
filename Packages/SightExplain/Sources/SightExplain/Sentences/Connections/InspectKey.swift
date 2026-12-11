// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The sentence of a held line at 16× that follows its first sentence (`HeldKey`, `NeutralKey`): what Sight did with
/// the connections and how the hold stands, as B10 has it (`WordsKey` says how they are looked up). Its object is "the
/// connection" for one, or a count ("3 connections", "at least 3 connections"), which takes "them" (the lead's ruling
/// R5 on M2-10). A name only the program gave is `ClaimKey`'s.
///
/// Words from B10 say so; the rest are proposals, listed for the guide.
enum InspectKey: WordsKey {
    /// "Sight held the connection and you kept it stopped." (B10).
    case heldKeptStopped
    /// "Sight held 3 connections and you kept them stopped." Proposal.
    case heldKeptStoppedPlural
    /// "Sight held the connection and is waiting for you." Proposal, after B10.
    case heldWaiting
    /// "Sight held the connection, and it stopped by itself when no one answered." Proposal, after B10.
    case heldStoppedAtTimeout
    /// "Sight held 3 connections, and they stopped by themselves when no one answered." Proposal.
    case heldStoppedAtTimeoutPlural
    /// "Sight held the connection and you allowed it once." Proposal, after B10.
    case heldAllowedOnce
    /// "Sight held 3 connections and you allowed them once." Proposal.
    case heldAllowedOncePlural
    /// "Sight held the connection and you allowed it for that session." Proposal, after B10.
    case heldAllowedForSession
    /// "Sight held 3 connections and you allowed them for that session." Proposal.
    case heldAllowedForSessionPlural
    /// "Sight held the connection and you added it to Claude Code's scope." Proposal, after B10.
    case heldAddedToScope
    /// "Sight held the connection and you added it to its scope.", for an agent with no name to show. Proposal.
    case heldAddedToItsScope
    /// "Sight held the connection.", for a line that closed while its hold still read as waiting. Proposal.
    case held
    /// "Nothing was sent.", after a held line's sentence when nothing was sent at all (B10).
    case nothingWasSent

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .heldKeptStopped:
            LocalizedStringResource(
                "Sight held \(first) and you kept it stopped.",
                comment: "A held connection (16×). The argument is 'the connection'."
            )
        case .heldKeptStoppedPlural:
            LocalizedStringResource(
                "Sight held \(first) and you kept them stopped.",
                comment: "Held connections (16×). The argument is a count, such as '3 connections'."
            )
        case .heldWaiting:
            LocalizedStringResource(
                "Sight held \(first) and is waiting for you.",
                comment: "A held connection (16×). The argument is 'the connection' or a count of connections."
            )
        case .heldStoppedAtTimeout:
            LocalizedStringResource(
                "Sight held \(first), and it stopped by itself when no one answered.",
                comment: "A held connection (16×). The argument is 'the connection'."
            )
        case .heldStoppedAtTimeoutPlural:
            LocalizedStringResource(
                "Sight held \(first), and they stopped by themselves when no one answered.",
                comment: "Held connections (16×). The argument is a count, such as '3 connections'."
            )
        case .heldAllowedOnce:
            LocalizedStringResource(
                "Sight held \(first) and you allowed it once.",
                comment: "A held connection (16×). The argument is 'the connection'."
            )
        case .heldAllowedOncePlural:
            LocalizedStringResource(
                "Sight held \(first) and you allowed them once.",
                comment: "Held connections (16×). The argument is a count, such as '3 connections'."
            )
        case .heldAllowedForSession:
            LocalizedStringResource(
                "Sight held \(first) and you allowed it for that session.",
                comment: "A held connection (16×). The argument is 'the connection'."
            )
        case .heldAllowedForSessionPlural:
            LocalizedStringResource(
                "Sight held \(first) and you allowed them for that session.",
                comment: "Held connections (16×). The argument is a count, such as '3 connections'."
            )
        case .heldAddedToScope:
            LocalizedStringResource(
                "Sight held \(first) and you added it to \(second)'s scope.",
                comment: "A held connection (16×). 'It' is where it went. Args: 'the connection' or a count, the agent."
            )
        case .heldAddedToItsScope:
            LocalizedStringResource(
                "Sight held \(first) and you added it to its scope.",
                comment: "A held connection (16×), its agent with no name to show. The argument is 'the connection'."
            )
        case .held:
            LocalizedStringResource(
                "Sight held \(first).",
                comment: "A held connection, its answer not known (16×). The argument is 'the connection' or a count."
            )
        case .nothingWasSent:
            LocalizedStringResource("Nothing was sent.", comment: "After a held connection's sentence (16×).")
        }
    }
}
