// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that say why nothing tells what an agent's session was connected to. `WordsKey` says how they are found.
///
/// A person can add any app to the list of browsers, so Sight says that it *treats* an agent as a browser and never
/// that the agent is one. They name a state, since a look does not see who opened a connection. All of them are
/// proposals (`../decisions.md` #98), listed in `docs/engineering/views.md` §14.9.
enum UnkeptPlacesKey: WordsKey {
    /// "Sight treats Example Browser as a browser and doesn't keep what it's connected to.": the agent's row in the
    /// list, and in Network. Proposal.
    case treatedAsBrowser
    /// "Sight doesn't keep the addresses of 3 connections it treats as a browser's.": in Network, beside the addresses
    /// of the agent's other sessions, where the sentence above would deny them. Proposal.
    case connectionsTreatedAsBrowsers
    /// "Sight doesn't keep the address of 1 connection it treats as a browser's." Proposal.
    case connectionTreatedAsBrowsers
    /// "Sight treats Example Browser as a browser, so it doesn't keep what this session was connected to. Its times are
    /// kept, and its amounts where Sight could see them.": the session's page. Proposal.
    case sessionTreatedAsBrowser
    /// "Its signature is on Sight's list of browsers.": the reason. Proposal.
    case listedSignature
    /// "It's part of your default browser.": the reason, for an agent the person named. Proposal.
    case inDefaultBrowser
    /// "It's part of an app on your list of browsers.": the reason, for an agent the person named. It has to be true of
    /// an earlier default browser too, which nobody added. Proposal.
    case inAddedApp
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
                "Sight treats \(first) as a browser and doesn't keep what it's connected to.",
                comment: "In the Agents list, under an agent. Not 'is a browser': that is not known. Args: the agent."
            )
        case .connectionsTreatedAsBrowsers:
            LocalizedStringResource(
                "Sight doesn't keep the addresses of \(first) connections it treats as a browser's.",
                comment: "In Network, under an agent's other addresses. The argument is a count (2 or more)."
            )
        case .connectionTreatedAsBrowsers:
            LocalizedStringResource(
                "Sight doesn't keep the address of \(first) connection it treats as a browser's.",
                comment: "In Network, under an agent's other addresses. The argument is 1."
            )
        case .sessionTreatedAsBrowser:
            LocalizedStringResource(
                """
                Sight treats \(first) as a browser, so it doesn't keep what this session was connected to. \
                Its times are kept, and its amounts where Sight could see them.
                """,
                comment: "On an agent session's page, in place of what it was connected to. Args: the agent."
            )
        case .listedSignature, .inDefaultBrowser, .inAddedApp:
            ground
        case .startNotToldInTime:
            LocalizedStringResource(
                """
                Sight couldn't check in time which program started this session, \
                so it didn't keep what the session was connected to.
                """,
                comment: "On an agent session's page, in place of what it was connected to."
            )
        case .sessionNotKept:
            LocalizedStringResource(
                "Sight didn't keep what this session was connected to.",
                comment: "On an agent session's page, in place of what it was connected to, with no reason to give."
            )
        }
    }

    /// Why Sight treats an agent as a browser.
    private var ground: LocalizedStringResource {
        switch self {
        case .inDefaultBrowser:
            LocalizedStringResource(
                "It's part of your default browser.",
                comment: "Why Sight treats an agent as a browser. “It” is the agent's program."
            )
        case .inAddedApp:
            LocalizedStringResource(
                "It's part of an app on your list of browsers.",
                comment: """
                Why Sight treats an agent as a browser. “It” is the agent's program. The person added the app in \
                Settings, or it was their default browser before.
                """
            )
        default:
            LocalizedStringResource(
                "Its signature is on Sight's list of browsers.",
                comment: "Why Sight treats an agent as a browser."
            )
        }
    }
}
