// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the line that says what else is online, under Glance's agents (A3, F1; `WordsKey` says how they are
/// looked up). Each form is one key, since "is" and "are" go with what is counted. The first five follow the rows of
/// agents and bots; the last five stand alone, where "also" would point at nothing.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §16.1.
enum AlsoOnlineKey: WordsKey {
    /// "5 apps and macOS are also online." (A3; copy guide §5, State sheets, with 38).
    case appsAndMacOSToo
    /// "1 app and macOS are also online." Proposal.
    case appAndMacOSToo
    /// "5 apps are also online." Proposal.
    case appsToo
    /// "1 app is also online." Proposal.
    case appToo
    /// "macOS is also online." (F1, Very little; copy guide §5, State sheets).
    case macOSToo
    /// "5 apps and macOS are online." Proposal.
    case appsAndMacOS
    /// "1 app and macOS are online." Proposal.
    case appAndMacOS
    /// "5 apps are online." Proposal.
    case apps
    /// "1 app is online." Proposal.
    case app
    /// "macOS is online." Proposal.
    case macOS

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .appsAndMacOSToo:
            LocalizedStringResource(
                "\(first) apps and macOS are also online.",
                comment: "Under the agents in Glance. The argument is how many apps (2 or more), or 'At least 5'."
            )
        case .appAndMacOSToo:
            LocalizedStringResource(
                "\(first) app and macOS are also online.",
                comment: "Under the agents in Glance: one app. The argument is 1, or 'At least 1'."
            )
        case .appsToo:
            LocalizedStringResource(
                "\(first) apps are also online.",
                comment: "Under the agents in Glance. The argument is how many apps (2 or more), or 'At least 5'."
            )
        case .appToo:
            LocalizedStringResource(
                "\(first) app is also online.",
                comment: "Under the agents in Glance: one app. The argument is 1, or 'At least 1'."
            )
        case .macOSToo:
            LocalizedStringResource("macOS is also online.", comment: "Under the agents in Glance: no app is.")
        case .appsAndMacOS:
            LocalizedStringResource(
                "\(first) apps and macOS are online.",
                comment: "In Glance, with no agent. The argument is how many apps (2 or more), or 'At least 5'."
            )
        case .appAndMacOS:
            LocalizedStringResource(
                "\(first) app and macOS are online.",
                comment: "In Glance, with no agent: one app. The argument is 1, or 'At least 1'."
            )
        case .apps:
            LocalizedStringResource(
                "\(first) apps are online.",
                comment: "In Glance, with no agent. The argument is how many apps (2 or more), or 'At least 5'."
            )
        case .app:
            LocalizedStringResource(
                "\(first) app is online.",
                comment: "In Glance, with no agent: one app. The argument is 1, or 'At least 1'."
            )
        case .macOS:
            LocalizedStringResource("macOS is online.", comment: "In Glance, with no agent and no app online.")
        }
    }
}
