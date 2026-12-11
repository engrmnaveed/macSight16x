// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The first sentence of a held or stopped line, at 1× and 16×, for a line whose every connection was seen to be opened
/// on this Mac (`WordsKey` says how they are looked up); `NeutralKey` has the words for one with a connection that was
/// not. What follows it at 1× is `AnswerKey`'s, and at 16× `InspectKey`'s. The lead ("Held:", "Stopped:") is apart
/// (`ConnectionPhrase`), so the timeline can style it.
///
/// Words from the copy guide say so; the rest are proposals, listed for the guide.
enum HeldKey: WordsKey {
    /// "Claude Code tried to send 1.2 MB to files.drop.example." (copy guide §3, Held; Held, then kept stopped), or
    /// "tried to send data to" when the amount is not known. The form with "data" is a proposal (plan part 3).
    case triedToSend
    /// "Codex tried to reach an address Sight doesn't recognize (203.0.113.42)." (§3, Stopped).
    case triedToReach

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .triedToSend:
            LocalizedStringResource(
                "\(first) tried to send \(second) to \(third).",
                comment: "After 'Held:' or 'Stopped:', or at 16×. Args: the actor, a size or 'data', where it went."
            )
        case .triedToReach:
            LocalizedStringResource(
                "\(first) tried to reach \(second).",
                comment: "After 'Stopped:'. Args: the actor, where it went."
            )
        }
    }
}
