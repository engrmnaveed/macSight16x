// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words under a folded destinations list (B9): how many more places "Show all" adds, and the button (`WordsKey`
/// says how they are looked up; `LedgerFold` which are said).
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerFoldKey: WordsKey {
    // How many more, which begins the line.

    /// "29 more services". Part of B9's "29 more services, all in scope or allowed."
    case moreServices
    /// "1 more service". Proposal.
    case moreService
    /// "202 more addresses". Proposal.
    case moreAddresses
    /// "1 more address". Proposal.
    case moreAddress
    /// "2,034 more places": where another account's are among them, which the day's sentence does not count. Proposal.
    case hiddenPlaces
    /// "1 more place": another account's. Proposal.
    case hiddenPlace
    /// "16 more apps": on a day shown by program. Every agent and bot shows, so none is among them. Proposal.
    case moreApps
    /// "1 more app". Proposal.
    case moreApp

    // The line. With nothing to add, "16 more services." is `AgentStatusKey.oneClause`, one key for one text.

    /// "29 more services, all in scope or allowed." (B9).
    case moreCalm
    /// "1 more service, in scope or allowed." Proposal.
    case oneMoreCalm
    /// "10 more services, 1 held.": where a connection to one of them is. Proposal.
    case moreHeld
    /// "10 more services, 2 stopped.": where a connection to two of them was. Proposal.
    case moreStopped
    /// "10 more services, 1 held and 2 stopped." Proposal.
    case moreHeldAndStopped

    // The button.

    /// "Show all 41" (B9).
    case showAll
    /// "Show the first 200": where the list has more rows than it may show. Proposal.
    case showFirst

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .moreServices:
            LocalizedStringResource("\(first) more services", comment: "How many more there are (2 or more).")
        case .moreService:
            LocalizedStringResource("\(first) more service", comment: "One more. The argument is 1.")
        case .moreAddresses:
            LocalizedStringResource(
                "\(first) more addresses",
                comment: "How many more there are (2 or more), none with a name."
            )
        case .moreAddress:
            LocalizedStringResource("\(first) more address", comment: "One more, with no name. The argument is 1.")
        case .hiddenPlaces:
            LocalizedStringResource(
                "\(first) more places",
                comment: "How many more there are (2 or more), some of them another account's."
            )
        case .hiddenPlace:
            LocalizedStringResource("\(first) more place", comment: "One more, another account's. The argument is 1.")
        case .moreApps:
            LocalizedStringResource("\(first) more apps", comment: "How many more apps were online today (2 or more).")
        case .moreApp:
            LocalizedStringResource("\(first) more app", comment: "One more app was online today. The argument is 1.")
        case .moreCalm:
            LocalizedStringResource(
                "\(first), all in scope or allowed.",
                comment: "Beside 'Show all'. The argument is such as '29 more services'."
            )
        case .oneMoreCalm:
            LocalizedStringResource(
                "\(first), in scope or allowed.",
                comment: "Beside 'Show all'. The argument is '1 more service' or '1 more address'."
            )
        case .moreHeld:
            LocalizedStringResource(
                "\(first), \(second) held.",
                comment: "Beside 'Show all'. The arguments are such as '10 more services', and how many are held."
            )
        case .moreStopped:
            LocalizedStringResource(
                "\(first), \(second) stopped.",
                comment: "Beside 'Show all'. The arguments are such as '10 more services', and how many were stopped."
            )
        case .moreHeldAndStopped:
            LocalizedStringResource(
                "\(first), \(second) held and \(third) stopped.",
                comment: "Beside 'Show all'. The arguments are such as '10 more services', and two counts of them."
            )
        case .showAll:
            LocalizedStringResource(
                "Show all \(first)",
                comment: "Button under the destinations list. The argument is how many rows there are in all."
            )
        case .showFirst:
            LocalizedStringResource(
                "Show the first \(first)",
                comment: "Button under a destinations list too long to show whole. The argument is how many it shows."
            )
        }
    }
}
