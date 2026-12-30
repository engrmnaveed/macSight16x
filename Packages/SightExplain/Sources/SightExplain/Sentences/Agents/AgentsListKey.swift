// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words the Agents list needs once it is fed (B6; `WordsKey` says how they are looked up): an app's own row, the
/// browsers' line, another account's program, the rows not drawn and the possible agents' group. "8 connections" is
/// `CountPhrase.connections`, "Another account on this Mac" is `RowKey.anotherAccount`, and two sentences are joined by
/// `StatusKey.twoSentences`, each one key wherever it is shown.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §14.5.
enum AgentsListKey: WordsKey {
    /// "1 connection": what a browser did, or another app with a place that is not kept. Proposal.
    case connection
    /// "Online today": something that connected, with no figure known exactly. Proposal.
    case onlineToday
    /// "Sight doesn't keep what the apps on your list of browsers are connected to." Proposal (`../decisions.md` #98):
    /// over the apps, why such an app's row counts connections and no services. A browser that is not on the list can
    /// have its row there too, with its services. A state, since a look does not see who opened a connection.
    case listedBrowsersNotKept
    /// "Sight doesn't keep what browsers are connected to." Proposal (`../decisions.md` #98): in Network, under the
    /// "Not kept" of a browser that is on the list.
    case browsersNotKept
    /// "Another account on this Mac · 1 connection · sent 12 KB". Proposal (`../decisions.md` #62 a).
    case anotherAccountAnd
    /// "Today: 9 services · sent 640 KB". Proposal: the figures of a session that began before today, which are of
    /// today's part of it. The colon is the guide's for a word that says what follows ("New: ", "Held: ").
    case todaysPart
    /// "sent 640 KB today". Proposal: the same in the long form of the list, where the size stands alone.
    case sentToday
    /// "3 more rows aren't shown." Proposal.
    case rowsNotShown
    /// "1 more row isn't shown." Proposal.
    case rowNotShown
    /// "Some are possible agents." Proposal: among the rows not shown.
    case someArePossibleAgents
    /// "It's a possible agent." Proposal: the one row not shown.
    case isPossibleAgent
    /// "Some are reachable from your network." Proposal: among the rows not shown.
    case someAreReachable
    /// "It's reachable from your network." Proposal: the one row not shown.
    case isReachable
    /// "Some may be reachable from your network." Proposal: among the rows not shown, how far is not known.
    case someMayBeReachable
    /// "It may be reachable from your network." Proposal: the one row not shown, how far is not known.
    case mayBeReachable
    /// "Possible agents": their group in the long form of the list. Proposal.
    case possibleAgents
    /// "2 programs may be agents." Proposal: the status line with possible agents and no agent or bot.
    case programsMayBeAgents
    /// "1 program may be an agent." Proposal.
    case programMayBeAnAgent

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .connection:
            LocalizedStringResource(
                "\(first) connection",
                comment: "What an app did today, where a place isn't kept: one connection. The argument is 1."
            )
        case .onlineToday:
            LocalizedStringResource("Online today", comment: "An app that connected today, with no figure known.")
        case .listedBrowsersNotKept:
            LocalizedStringResource(
                "Sight doesn't keep what the apps on your list of browsers are connected to.",
                comment: "Above the apps in the Agents list: why such an app has a count of connections, not services."
            )
        case .browsersNotKept:
            LocalizedStringResource(
                "Sight doesn't keep what browsers are connected to.",
                comment: "In Network, under “Not kept” in the row of a browser that is on the list."
            )
        case .anotherAccountAnd:
            LocalizedStringResource(
                "Another account on this Mac · \(first)",
                comment: "A program another account runs. The argument is what it did, such as '1 connection'."
            )
        case .todaysPart:
            LocalizedStringResource(
                "Today: \(first)",
                comment: "A session that began before today: what it did today, such as '9 services · sent 640 KB'."
            )
        case .sentToday:
            LocalizedStringResource(
                "sent \(first) today",
                comment: "A session that began before today: what it sent today, '1 MB' or 'at least 1 MB'."
            )
        case .rowsNotShown:
            LocalizedStringResource(
                "\(first) more rows aren't shown.",
                comment: "Under the Agents list: rows left out of a long list (2 or more). The argument is the count."
            )
        case .rowNotShown:
            LocalizedStringResource(
                "\(first) more row isn't shown.",
                comment: "Under the Agents list: one row left out of a long list. The argument is 1."
            )
        case .someArePossibleAgents:
            LocalizedStringResource(
                "Some are possible agents.",
                comment: "After '3 more rows aren't shown.': some of those rows are programs that may be agents."
            )
        case .isPossibleAgent:
            LocalizedStringResource(
                "It's a possible agent.",
                comment: "After '1 more row isn't shown.': that row is a program that may be an agent."
            )
        case .someAreReachable:
            LocalizedStringResource(
                "Some are reachable from your network.",
                comment: "After '3 more rows aren't shown.': some of those accept connections from the network."
            )
        case .isReachable:
            LocalizedStringResource(
                "It's reachable from your network.",
                comment: "After '1 more row isn't shown.': it accepts connections from the network."
            )
        case .someMayBeReachable:
            LocalizedStringResource(
                "Some may be reachable from your network.",
                comment: "After '3 more rows aren't shown.': some of those accept connections, from how far not known."
            )
        case .mayBeReachable:
            LocalizedStringResource(
                "It may be reachable from your network.",
                comment: "After '1 more row isn't shown.': it accepts connections, from how far is not known."
            )
        case .possibleAgents:
            LocalizedStringResource("Possible agents", comment: "The group of programs that may be agents.")
        case .programsMayBeAgents:
            LocalizedStringResource(
                "\(first) programs may be agents.",
                comment: "Agents list status: possible agents, and no agent or bot. The argument is the count."
            )
        case .programMayBeAnAgent:
            LocalizedStringResource(
                "\(first) program may be an agent.",
                comment: "Agents list status: one possible agent, and no agent or bot. The argument is 1."
            )
        }
    }
}
