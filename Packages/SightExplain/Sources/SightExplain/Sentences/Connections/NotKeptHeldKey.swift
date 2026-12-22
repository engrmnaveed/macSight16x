// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a held or stopped line whose destination is not kept (`WordsKey` says how they are looked up): those
/// `HeldKey`, `NeutralKey` and `NeutralRowKey` have, with the destination left out, as `NotKeptKey` leaves it out of a
/// flowing line. Several connections of one actor share the line and may have gone to several places, so "had 3
/// connections with an address" and "tried to send 1.2 MB to an address" could be false.
///
/// All are proposals, listed in `docs/engineering/views.md` §12.10.
enum NotKeptHeldKey: WordsKey {
    /// "Safari tried to send 1.2 MB.", after "Held:" or "Stopped:", for connections seen to be opened on this Mac.
    /// Proposal, after `HeldKey.triedToSend`.
    case triedToSend
    /// "Safari had 3 connections and tried to send 1.2 MB.", the neutral form. Proposal, after
    /// `NeutralKey.hadAndTriedToSend`.
    case hadAndTriedToSend
    /// "Safari had 3 connections.", after "Stopped:", the neutral form. Proposal, after `NeutralKey.had`.
    case had
    /// "Safari had 3 connections outside its scope.", after "Stopped:", for a line its scope stopped in Lockdown: the
    /// guide's "It's outside its scope." would have no destination to be about. Proposal.
    case hadOutsideScope
    /// "Had 3 connections". Proposal, after `NeutralRowKey.had`.
    case hadRow
    /// "Had 3 connections outside its scope". Proposal, after `NeutralRowKey.hadOutsideScope`.
    case hadOutsideScopeRow
    /// "You added the destination to Safari's scope.": a hold has one destination, whatever its count, and the sentence
    /// before names none. Proposal, after `AnswerKey.addedToScope`.
    case addedToScope
    /// "You added the destination to its scope.", for a subject with no name a sentence may show as it is. Proposal.
    case addedToItsScope

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .triedToSend:
            LocalizedStringResource(
                "\(first) tried to send \(second).",
                comment: "After 'Held:' or 'Stopped:', when Sight doesn't keep where. Args: actor, a size or 'data'."
            )
        case .hadAndTriedToSend:
            LocalizedStringResource(
                "\(first) had \(second) and tried to send \(third).",
                comment: "After 'Held:' or 'Stopped:', when Sight doesn't keep where. Args: actor, a count, a size."
            )
        case .had:
            LocalizedStringResource(
                "\(first) had \(second).",
                comment: "After 'Stopped:', when Sight doesn't keep where. Args: the actor, a count ('3 connections')."
            )
        case .hadOutsideScope:
            LocalizedStringResource(
                "\(first) had \(second) outside its scope.",
                comment: "After 'Stopped:', stopped by its scope, when Sight doesn't keep where. Args: actor, a count."
            )
        case .hadRow:
            LocalizedStringResource(
                "Had \(first)",
                comment: "Row (4×), stopped, when Sight doesn't keep where. The argument is a count ('3 connections')."
            )
        case .hadOutsideScopeRow:
            LocalizedStringResource(
                "Had \(first) outside its scope",
                comment: "Row (4×), stopped by its scope, when Sight doesn't keep where. The argument is a count."
            )
        case .addedToScope:
            LocalizedStringResource(
                "You added the destination to \(first)'s scope.",
                comment: "After a held line's sentence, when Sight doesn't keep where. The argument is the agent."
            )
        case .addedToItsScope:
            LocalizedStringResource(
                "You added the destination to its scope.",
                comment: "After a held line's sentence, when Sight doesn't keep where; no name to show."
            )
        }
    }
}
