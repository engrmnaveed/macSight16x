// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that say why nothing tells where an agent's session connected (`WordsKey` says how they are looked up).
///
/// An app can be on the list only because it told macOS that it opens web links, so Sight says that it *treats* an
/// agent as a browser and never that the agent is one. All of them are proposals (`../decisions.md` #98), listed in
/// `docs/engineering/views.md` §14.9.
enum UnkeptPlacesKey: WordsKey {
    /// "Sight treats Example Browser as a browser and doesn't keep where it connects.": the agent's row in the list.
    /// Proposal.
    case treatedAsBrowser
    /// "Sight treats Example Browser as a browser, so it doesn't keep where this session connected. Its times and
    /// amounts are kept.": the session's page. Proposal.
    case sessionTreatedAsBrowser
    /// "macOS lists it as an app that opens web links.": the reason. Proposal.
    case opensWebLinks
    /// "Its signature is on Sight's list of browsers.": the reason. Proposal.
    case listedSignature
    /// "Recent connections are shown in Network until ten minutes after they end." Proposal.
    case recentInNetwork
    /// "Sight couldn't tell in time which program started this session, so it didn't keep where it connected."
    /// Proposal: it says nothing of a browser.
    case startNotToldInTime
    /// "Sight didn't keep where this session connected.": nothing says why any more. Proposal.
    case sessionNotKept

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .treatedAsBrowser:
            LocalizedStringResource(
                "Sight treats \(first) as a browser and doesn't keep where it connects.",
                comment: "In the Agents list, under an agent. Not 'is a browser': that is not known. Args: the agent."
            )
        case .sessionTreatedAsBrowser:
            LocalizedStringResource(
                """
                Sight treats \(first) as a browser, so it doesn't keep where this session connected. \
                Its times and amounts are kept.
                """,
                comment: "On an agent session's page, in place of what it talked to. Args: the agent."
            )
        case .opensWebLinks:
            LocalizedStringResource(
                "macOS lists it as an app that opens web links.",
                comment: "Why Sight treats an agent as a browser."
            )
        case .listedSignature:
            LocalizedStringResource(
                "Its signature is on Sight's list of browsers.",
                comment: "Why Sight treats an agent as a browser."
            )
        case .recentInNetwork:
            LocalizedStringResource(
                "Recent connections are shown in Network until ten minutes after they end.",
                comment: "Where to see what a browser's session connects to now. Network is a section of the app."
            )
        case .startNotToldInTime:
            LocalizedStringResource(
                """
                Sight couldn't tell in time which program started this session, \
                so it didn't keep where it connected.
                """,
                comment: "On an agent session's page, in place of what it talked to."
            )
        case .sessionNotKept:
            LocalizedStringResource(
                "Sight didn't keep where this session connected.",
                comment: "On an agent session's page, in place of what it talked to, with no reason to give."
            )
        }
    }
}
