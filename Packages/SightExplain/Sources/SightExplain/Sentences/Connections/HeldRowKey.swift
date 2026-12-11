// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The phrase of a held or stopped line at 4×, beside the actor's name in its row (`WordsKey` says how they are looked
/// up). B4 names no destination in it: the row's Destination column does.
///
/// Words from B4 say so; the rest are proposals, listed for the guide.
enum HeldRowKey: WordsKey {
    /// "Tried to send 1.2 MB, waiting for you". Proposal, after B4.
    case triedToSendWaiting
    /// "Tried to send 1.2 MB, kept stopped by you" (B4).
    case triedToSendKeptStopped
    /// "Tried to send 1.2 MB, stopped by itself". Proposal, after B4.
    case triedToSendStoppedAtTimeout
    /// "Tried to send 1.2 MB, allowed once". Proposal, after B4.
    case triedToSendAllowedOnce
    /// "Tried to send 1.2 MB, allowed for this session". Proposal, after B4.
    case triedToSendAllowedForSession
    /// "Tried to send 1.2 MB, added to its scope". Proposal, after B4.
    case triedToSendAddedToScope
    /// "Tried to send 1.2 MB", for a line that closed while its hold still read as waiting. Proposal.
    case triedToSend
    /// "Tried to reach GitHub". Proposal, after B4.
    case triedToReach
    /// "Tried to reach an address outside its scope" (B4).
    case triedToReachOutsideScope

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .triedToSendWaiting:
            LocalizedStringResource(
                "Tried to send \(first), waiting for you",
                comment: "Row (4×), held. The argument is a size or 'data'."
            )
        case .triedToSendKeptStopped:
            LocalizedStringResource(
                "Tried to send \(first), kept stopped by you",
                comment: "Row (4×), held then kept stopped. The argument is a size or 'data'."
            )
        case .triedToSendStoppedAtTimeout:
            LocalizedStringResource(
                "Tried to send \(first), stopped by itself",
                comment: "Row (4×), held, stopped when no one answered. The argument is a size or 'data'."
            )
        case .triedToSendAllowedOnce:
            LocalizedStringResource(
                "Tried to send \(first), allowed once",
                comment: "Row (4×), held then allowed once. The argument is a size or 'data'."
            )
        case .triedToSendAllowedForSession:
            LocalizedStringResource(
                "Tried to send \(first), allowed for this session",
                comment: "Row (4×), held then allowed for the session. The argument is a size or 'data'."
            )
        case .triedToSendAddedToScope:
            LocalizedStringResource(
                "Tried to send \(first), added to its scope",
                comment: "Row (4×), held then added to the scope. The argument is a size or 'data'."
            )
        case .triedToSend:
            LocalizedStringResource(
                "Tried to send \(first)",
                comment: "Row (4×), held, its answer not known. The argument is a size or 'data'."
            )
        case .triedToReach:
            LocalizedStringResource("Tried to reach \(first)", comment: "Row (4×), stopped. The argument is where.")
        case .triedToReachOutsideScope:
            LocalizedStringResource(
                "Tried to reach \(first) outside its scope",
                comment: "Row (4×), stopped by its scope. The argument is where it went."
            )
        }
    }
}
