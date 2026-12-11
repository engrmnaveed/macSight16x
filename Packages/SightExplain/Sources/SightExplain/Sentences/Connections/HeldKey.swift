// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a held or stopped line at 1×, and of a stopped line at 16× (`WordsKey` says how they are looked up).
/// The lead ("Held:", "Stopped:") is apart (`ConnectionPhrase`), so the timeline can style it.
///
/// Words from the copy guide say so; the rest are proposals, listed for the guide.
enum HeldKey: WordsKey {
    /// "Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.", after "Held:" (copy guide §3, Held).
    case triedToSendWaiting
    /// "… You kept it stopped.", after "Stopped:" (§3, Held, then kept stopped).
    case triedToSendKeptStopped
    /// "… No one answered, so it stopped by itself.", after "Stopped:". Proposal.
    case triedToSendStoppedAtTimeout
    /// "… You allowed it once.", after "Held:". Proposal.
    case triedToSendAllowedOnce
    /// "… You allowed it for this session.", after "Held:". Proposal.
    case triedToSendAllowedForSession
    /// "… You added it to its scope.", after "Held:". Proposal.
    case triedToSendAddedToScope
    /// "Claude Code tried to send 1.2 MB to files.drop.example.", after "Held:", for a line that closed while its hold
    /// still read as waiting: never "Waiting for you." then. Proposal.
    case triedToSend
    /// "Codex tried to reach GitHub.", after "Stopped:", for a reason that has no words yet (M3-06). Proposal.
    case triedToReach
    /// "Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its scope.", after
    /// "Stopped:" (§3, Stopped).
    case triedToReachOutsideScope

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .triedToSendWaiting:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). Waiting for you.",
                comment: "After 'Held:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSendKeptStopped:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). You kept it stopped.",
                comment: "After 'Stopped:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSendStoppedAtTimeout:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). No one answered, so it stopped by itself.",
                comment: "After 'Stopped:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSendAllowedOnce:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). You allowed it once.",
                comment: "After 'Held:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSendAllowedForSession:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). You allowed it for this session.",
                comment: "After 'Held:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSendAddedToScope:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third). You added it to its scope.",
                comment: "After 'Held:'. Args: the actor, a size or 'data', where it went."
            )
        case .triedToSend:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third).",
                comment: "After 'Held:', the answer not known. Args: the actor, a size or 'data', where it went."
            )
        case .triedToReach:
            LocalizedStringResource(
                "\(first) tried to reach \(second).",
                comment: "After 'Stopped:'. Args: the actor, where it went."
            )
        case .triedToReachOutsideScope:
            LocalizedStringResource(
                "\(first) tried to reach \(second). It's outside its scope.",
                comment: "After 'Stopped:', stopped by its scope. Args: the actor, where it went."
            )
        }
    }
}
