// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for an app with an agent inside (M2-41; `WordsKey` says how they are looked up): what the Agents list says
/// under it, what Network says under one with an agent of its own, and the title of the row for the rest of the apps.
/// The mark's own words and the group's title are the views'.
///
/// Words from the copy guide say so; the rest are proposals, listed in `docs/engineering/views.md` §14.1.
enum AgentInsideKey: WordsKey {
    /// "Claude Code is running in it." (copy guide §3).
    case isRunning
    /// "Claude Code and Codex are running in it." (copy guide §3).
    case areRunning
    /// "Cursor's own agent can't be told apart from the app." (copy guide §3).
    case ownNotToldApart
    /// "This may include what Cursor's own agent connected to." (copy guide §3).
    case mayIncludeOwn
    /// "Other apps (6)" (copy guide §5): the row for the rest, under apps with the mark.
    case otherAppsCount
    /// "Other apps". Proposal: with no count known.
    case otherApps

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .isRunning:
            LocalizedStringResource(
                "\(first) is running in it.",
                comment: "In the Agents list, under an app. The argument is the one agent that runs inside the app."
            )
        case .areRunning:
            LocalizedStringResource(
                "\(first) are running in it.",
                comment: "In the Agents list, under an app. The argument is several agents, 'Claude Code and Codex'."
            )
        case .ownNotToldApart:
            LocalizedStringResource(
                "\(first)'s own agent can't be told apart from the app.",
                comment: "In the Agents list, under an app that has an agent of its own. The argument is the app."
            )
        case .mayIncludeOwn:
            LocalizedStringResource(
                "This may include what \(first)'s own agent connected to.",
                comment: "In Network, under the addresses of an app that has an agent of its own. Args: the app."
            )
        case .otherAppsCount:
            LocalizedStringResource(
                "Other apps (\(first))",
                comment: "Title of the row for the apps with no agent inside. The argument is a count, or 'at least 6'."
            )
        case .otherApps:
            LocalizedStringResource(
                "Other apps",
                comment: "Title of the row for the apps with no agent inside, with no count known."
            )
        }
    }
}
