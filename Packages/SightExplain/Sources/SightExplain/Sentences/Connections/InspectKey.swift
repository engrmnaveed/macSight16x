// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a held line at 16×, as B10 has them (`WordsKey` says how they are looked up). A name only the program
/// gave is `ClaimKey`'s.
///
/// Words from B10 say so; the rest are proposals, listed for the guide.
enum InspectKey: WordsKey {
    /// "Claude Code, through curl, tried to send 1.2 MB to files.drop.example. Sight held the connection and you kept
    /// it stopped." (B10).
    case heldKeptStopped
    /// "… Sight held the connection and is waiting for you." Proposal, after B10.
    case heldWaiting
    /// "… Sight held the connection, and it stopped by itself when no one answered." Proposal, after B10.
    case heldStoppedAtTimeout
    /// "… Sight held the connection and you allowed it once." Proposal, after B10.
    case heldAllowedOnce
    /// "… Sight held the connection and you allowed it for this session." Proposal, after B10.
    case heldAllowedForSession
    /// "… Sight held the connection and you added it to its scope." Proposal, after B10.
    case heldAddedToScope
    /// "… Sight held the connection.", for a line that closed while its hold still read as waiting. Proposal.
    case held
    /// "Nothing was sent.", after a held line's sentence when nothing was sent at all (B10).
    case nothingWasSent

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .heldKeptStopped:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). Sight held the connection and you kept it stopped.",
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .heldWaiting:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). Sight held the connection and is waiting for you.",
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .heldStoppedAtTimeout:
            LocalizedStringResource(
                """
                \(first) tried to send \(second) to \(third). \
                Sight held the connection, and it stopped by itself when no one answered.
                """,
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .heldAllowedOnce:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). Sight held the connection and you allowed it once.",
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .heldAllowedForSession:
            LocalizedStringResource(
                """
                \(first) tried to send \(second) to \(third). \
                Sight held the connection and you allowed it for this session.
                """,
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .heldAddedToScope:
            LocalizedStringResource(
                """
                \(first) tried to send \(second) to \(third). \
                Sight held the connection and you added it to its scope.
                """,
                comment: "A held connection (16×). Args: the actor, a size or 'data', where it went."
            )
        case .held:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). Sight held the connection.",
                comment: "A held connection, its answer not known (16×). Args: the actor, a size or 'data', where."
            )
        case .nothingWasSent:
            LocalizedStringResource("Nothing was sent.", comment: "After a held connection's sentence (16×).")
        }
    }
}
