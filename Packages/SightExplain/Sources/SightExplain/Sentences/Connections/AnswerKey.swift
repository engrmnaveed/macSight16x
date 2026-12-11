// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The second sentence of a held or stopped line at 1×: how the hold stands, or why the line was stopped (`WordsKey`
/// says how they are looked up). After "tried to send …" its "it" is what the actor tried; after "had 3 connections
/// with …" it is "them", by the count (`Plural`). "It" in "You added it to …" is where the connection went.
///
/// Words from the copy guide say so; the rest are proposals, listed for the guide.
enum AnswerKey: WordsKey {
    /// "Waiting for you." (copy guide §3, Held).
    case waiting
    /// "You kept it stopped." (§3, Held, then kept stopped).
    case keptStopped
    /// "You kept them stopped." Proposal: the plural.
    case keptStoppedPlural
    /// "No one answered, so it stopped by itself." Proposal.
    case stoppedAtTimeout
    /// "No one answered, so they stopped by themselves." Proposal.
    case stoppedAtTimeoutPlural
    /// "You allowed it once." Proposal.
    case allowedOnce
    /// "You allowed them once." Proposal.
    case allowedOncePlural
    /// "You allowed it for that session." Proposal ("that", read days later; the lead's ruling R9 on M2-10).
    case allowedForSession
    /// "You allowed them for that session." Proposal.
    case allowedForSessionPlural
    /// "You added it to Claude Code's scope." Proposal (the agent named, ruling R9).
    case addedToScope
    /// "You added it to its scope.", for a subject with no name a sentence may show as it is. Proposal.
    case addedToItsScope
    /// "It's outside its scope.", for a line its scope stopped in Lockdown (§3, Stopped).
    case outsideScope

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .waiting:
            LocalizedStringResource("Waiting for you.", comment: "After a held line's first sentence (1×).")
        case .keptStopped:
            LocalizedStringResource("You kept it stopped.", comment: "After a held line's first sentence (1×).")
        case .keptStoppedPlural:
            LocalizedStringResource("You kept them stopped.", comment: "After a sentence about held connections (1×).")
        case .stoppedAtTimeout:
            LocalizedStringResource(
                "No one answered, so it stopped by itself.",
                comment: "After a held line's first sentence (1×)."
            )
        case .stoppedAtTimeoutPlural:
            LocalizedStringResource(
                "No one answered, so they stopped by themselves.",
                comment: "After a sentence about held connections (1×)."
            )
        case .allowedOnce:
            LocalizedStringResource("You allowed it once.", comment: "After a held line's first sentence (1×).")
        case .allowedOncePlural:
            LocalizedStringResource("You allowed them once.", comment: "After a sentence about held connections (1×).")
        case .allowedForSession:
            LocalizedStringResource(
                "You allowed it for that session.",
                comment: "After a held line's first sentence (1×)."
            )
        case .allowedForSessionPlural:
            LocalizedStringResource(
                "You allowed them for that session.",
                comment: "After a sentence about held connections (1×)."
            )
        case .addedToScope:
            LocalizedStringResource(
                "You added it to \(first)'s scope.",
                comment: "After a held line's first sentence (1×). 'It' is where it went. The argument is the agent."
            )
        case .addedToItsScope:
            LocalizedStringResource(
                "You added it to its scope.",
                comment: "After a held line's first sentence (1×), when the agent has no name to show."
            )
        case .outsideScope:
            LocalizedStringResource(
                "It's outside its scope.",
                comment: "After 'Stopped:' and the line's first sentence, stopped by its scope (1×)."
            )
        }
    }
}
