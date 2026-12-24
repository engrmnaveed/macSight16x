// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that say why nothing tells where an agent's session connected (`WordsKey` says how they are looked up).
///
/// An app can be on the list only because it told macOS that it opens web links, so Sight says that it *treats* an
/// agent as a browser and never that the agent is one. Nor does it say that a session connected, but what it was
/// connected to, since Sight does not see who opened a connection. All of them are proposals (`../decisions.md` #98),
/// listed in `docs/engineering/views.md` §14.9.
enum UnkeptPlacesKey: WordsKey {
    /// "Sight treats Example Browser as a browser and doesn't keep what it is connected to.": the agent's row in the
    /// list. Proposal.
    case treatedAsBrowser
    /// "Sight treats Example Browser as a browser, so it doesn't keep what this session was connected to. Its times are
    /// kept, and its amounts where Sight could see them.": the session's page. Proposal.
    case sessionTreatedAsBrowser
    /// "It's part of an app that macOS lists as able to open web links.": the reason. The agent can be a program inside
    /// the app and not the app itself. Proposal.
    case opensWebLinks
    /// "Its signature is on Sight's list of browsers.": the reason. Proposal.
    case listedSignature
    /// "Recent connections are shown in Network for up to ten minutes after they end." They go earlier when Sight quits
    /// or holds as many as it can. Proposal.
    case recentInNetwork
    /// "Sight couldn't check in time which program started this session, so it didn't keep what the session was
    /// connected to." Proposal: it says nothing of a browser. It also stands where the program was known and its
    /// signature was not.
    case startNotToldInTime
    /// "Sight didn't keep what this session was connected to.": nothing says why any more. Proposal.
    case sessionNotKept

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .treatedAsBrowser:
            LocalizedStringResource(
                "Sight treats \(first) as a browser and doesn't keep what it is connected to.",
                comment: "In the Agents list, under an agent. Not 'is a browser': that is not known. Args: the agent."
            )
        case .sessionTreatedAsBrowser:
            LocalizedStringResource(
                """
                Sight treats \(first) as a browser, so it doesn't keep what this session was connected to. \
                Its times are kept, and its amounts where Sight could see them.
                """,
                comment: "On an agent session's page, in place of what it talked to. Args: the agent."
            )
        case .opensWebLinks:
            LocalizedStringResource(
                "It's part of an app that macOS lists as able to open web links.",
                comment: "Why Sight treats an agent as a browser. 'It' is the agent: the app, or a program in it."
            )
        case .listedSignature:
            LocalizedStringResource(
                "Its signature is on Sight's list of browsers.",
                comment: "Why Sight treats an agent as a browser."
            )
        case .recentInNetwork:
            LocalizedStringResource(
                "Recent connections are shown in Network for up to ten minutes after they end.",
                comment: "Where to see what a browser's session connects to now. Network is a section of the app."
            )
        case .startNotToldInTime:
            LocalizedStringResource(
                """
                Sight couldn't check in time which program started this session, \
                so it didn't keep what the session was connected to.
                """,
                comment: "On an agent session's page, in place of what it talked to."
            )
        case .sessionNotKept:
            LocalizedStringResource(
                "Sight didn't keep what this session was connected to.",
                comment: "On an agent session's page, in place of what it talked to, with no reason to give."
            )
        }
    }
}
