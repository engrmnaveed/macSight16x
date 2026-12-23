// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The one line that says why an answer is missing from the hold prompt (`WordsKey` says how they are looked up;
/// `HoldText.limit` says which). An answer that could not work is left out, never drawn grey.
///
/// All are proposals, listed in `docs/engineering/views.md` §12.11.
enum HoldLimitKey: WordsKey {
    /// "A lasting answer would cover everything at this address, so Sight can only allow it once."
    case everythingAtAddress
    /// "Sight can't make a lasting answer for this name, so it can only allow it once."
    case nameNotUsable
    /// "Sight can't see where this goes, so it can only allow it once."
    case placeNotSeen
    /// "Sight can't tell which side opened this, so it can only allow it once."
    case sideNotKnown
    /// "Sight can't be sure which program this is, so it can only allow it once."
    case programNotSure

    /// "Sight can't allow one port of this Mac for a session, but you can add it to the scope."
    case portForSession
    /// "Sight can't allow incoming connections for a session, but you can add this to the scope."
    case incomingForSession

    /// "A rule you set holds this, so adding it to the scope wouldn't change that." True also of a rule that only may
    /// cover it: that is what holds it.
    case ruleHolds
    /// "It's on the Always ask list, so adding it to the scope wouldn't change that."
    case alwaysAskHolds
    /// "It may be on the Always ask list, so adding it to the scope wouldn't change that.", where nothing says for
    /// certain that it is (`DecisionFacts.isConfirmed`).
    case alwaysAskMayHold
    /// "It was started in a session whose limits apply too, so adding it to the scope wouldn't change that." They may
    /// be as strict as its own limits, not stricter (policy-engine §2).
    case outerSessionHolds

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "On the hold prompt, under the answers: why one of them is not there."
        return switch self {
        case .everythingAtAddress:
            LocalizedStringResource(
                "A lasting answer would cover everything at this address, so Sight can only allow it once.",
                comment: comment
            )
        case .nameNotUsable:
            LocalizedStringResource(
                "Sight can't make a lasting answer for this name, so it can only allow it once.",
                comment: comment
            )
        case .placeNotSeen:
            LocalizedStringResource("Sight can't see where this goes, so it can only allow it once.", comment: comment)
        case .sideNotKnown:
            LocalizedStringResource(
                "Sight can't tell which side opened this, so it can only allow it once.",
                comment: comment
            )
        case .programNotSure:
            LocalizedStringResource(
                "Sight can't be sure which program this is, so it can only allow it once.",
                comment: comment
            )
        case .portForSession:
            LocalizedStringResource(
                "Sight can't allow one port of this Mac for a session, but you can add it to the scope.",
                comment: comment
            )
        case .incomingForSession:
            LocalizedStringResource(
                "Sight can't allow incoming connections for a session, but you can add this to the scope.",
                comment: comment
            )
        case .ruleHolds:
            LocalizedStringResource(
                "A rule you set holds this, so adding it to the scope wouldn't change that.",
                comment: comment
            )
        case .alwaysAskHolds:
            LocalizedStringResource(
                "It's on the Always ask list, so adding it to the scope wouldn't change that.",
                comment: comment
            )
        case .alwaysAskMayHold:
            LocalizedStringResource(
                "It may be on the Always ask list, so adding it to the scope wouldn't change that.",
                comment: comment
            )
        case .outerSessionHolds:
            LocalizedStringResource(
                "It was started in a session whose limits apply too, so adding it to the scope wouldn't change that.",
                comment: comment
            )
        }
    }
}
