// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the permission patterns (copy guide §3, from Permission use to Not visible), at 1× and as a row's
/// phrase at 4× (`WordsKey` says how they are looked up). What is said of the permission itself is
/// `PermissionPhrase`'s.
///
/// Words from the guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §12.7. A row's
/// phrase is the 1× sentence without its subject, as B4's "Used your microphone for 43 min" is.
enum PermissionKey: WordsKey {
    /// "Zoom used your microphone for 43 min." (§3, Permission use).
    case usedFor
    /// "Zoom used your microphone." Proposal: how long is not known.
    case used
    /// "Used your microphone for 43 min" (B4).
    case usedForRow
    /// "Used your microphone". Proposal.
    case usedRow
    /// "Raycast was given Accessibility." (§3, Permission granted).
    case wasGiven
    /// "Was given Accessibility". Proposal.
    case wasGivenRow
    /// "Claude Code can read all your files through Terminal." (§3, Inherited access).
    case canThrough
    /// "Can read all your files through Terminal". Proposal.
    case canThroughRow
    /// "Claude Code can read all your files through the app it runs in." Proposal: the app's name holds a bracket, so
    /// it does not stand beside "through" (the lead's ruling N4 on M2-10).
    case canThroughItsApp
    /// "Can read all your files through the app it runs in". Proposal.
    case canThroughItsAppRow
    /// "Loom can use your camera and hasn't in 90 days." (§3, Unused grant).
    case unused
    /// "Can use your camera and hasn't in 90 days". Proposal.
    case unusedRow
    /// "Sight can see that Raycast has Accessibility, not what it does with it." (§3, Not visible).
    case notVisible
    /// "Has Accessibility · use not visible". Proposal, after B18's "Not visible".
    case notVisibleRow

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .usedFor:
            LocalizedStringResource(
                "\(first) used \(second) for \(third).",
                comment: "An app used a permission (1×). Args: the app, what it used ('your microphone'), how long."
            )
        case .used:
            LocalizedStringResource(
                "\(first) used \(second).",
                comment: "An app used a permission, for how long not known (1×). Args: the app, what it used."
            )
        case .usedForRow:
            LocalizedStringResource(
                "Used \(first) for \(second)",
                comment: "A permission use in a row beside the app (4×). Args: what it used, how long."
            )
        case .usedRow:
            LocalizedStringResource(
                "Used \(first)",
                comment: "A permission use in a row beside the app, length not known (4×). The argument is what."
            )
        case .wasGiven:
            LocalizedStringResource(
                "\(first) was given \(second).",
                comment: "macOS gave an app a permission (1×). Args: the app, the permission ('Accessibility')."
            )
        case .wasGivenRow:
            LocalizedStringResource(
                "Was given \(first)",
                comment: "A permission given, in a row beside the app (4×). The argument is the permission."
            )
        case .canThrough:
            LocalizedStringResource(
                "\(first) can \(second) through \(third).",
                comment: "An agent has an app's permission by running in it (1×). Args: the agent, what, the app."
            )
        case .canThroughRow:
            LocalizedStringResource(
                "Can \(first) through \(second)",
                comment: "Access inherited from an app, in a row beside the agent (4×). Args: what it can do, the app."
            )
        case .canThroughItsApp:
            LocalizedStringResource(
                "\(first) can \(second) through the app it runs in.",
                comment: "An agent has an app's permission by running in it, app not named (1×). Args: the agent, what."
            )
        case .canThroughItsAppRow:
            LocalizedStringResource(
                "Can \(first) through the app it runs in",
                comment: "Access inherited from an app not named, in a row (4×). The argument is what it can do."
            )
        case .unused:
            LocalizedStringResource(
                "\(first) can \(second) and hasn't in \(third).",
                comment: "An app holds a permission it has not used (1×). Args: the app, what it can do, how long."
            )
        case .unusedRow:
            LocalizedStringResource(
                "Can \(first) and hasn't in \(second)",
                comment: "A permission not used, in a row beside the app (4×). Args: what it can do, how long."
            )
        case .notVisible:
            LocalizedStringResource(
                "Sight can see that \(first) has \(second), not what it does with it.",
                comment: "macOS reports the grant but not its use (1×). Args: the app, the permission's name."
            )
        case .notVisibleRow:
            LocalizedStringResource(
                "Has \(first) · use not visible",
                comment: "A permission whose use macOS does not report, in a row (4×). The argument is the permission."
            )
        }
    }
}
