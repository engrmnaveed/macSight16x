// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for the places past the most a day lists (`LedgerDay.placesNotListed(context:)`; `WordsKey` says how they
/// are looked up). Each count can be "at least 1,204" too (`ConnectionPhrase.atLeast`).
///
/// All are proposals, listed in `docs/engineering/views.md` §15.2: no frame draws a day too big to list whole.
enum LedgerRestKey: WordsKey {
    /// "And 1,204 more places, not listed here." Proposal.
    case morePlaces
    /// "And 1 more place, not listed here." Proposal.
    case morePlace
    /// "And 40 more places of another account, not listed here." Proposal.
    case anotherAccountsPlaces
    /// "And 1 more place of another account, not listed here." Proposal.
    case anotherAccountsPlace
    /// "Among them, 3 connections were stopped." Proposal.
    case someStopped
    /// "Among them, 1 connection was stopped." Proposal.
    case oneStopped
    /// "Among them, 3 connections are held." Proposal.
    case someHeld
    /// "Among them, 1 connection is held." Proposal.
    case oneHeld
    /// "Among them, 3 connections were held, and their answers aren't known." Proposal.
    case someHeldAnswerNotKnown
    /// "Among them, 1 connection was held, and its answer isn't known." Proposal.
    case oneHeldAnswerNotKnown
    /// "Among them, 3 connections were noted." Proposal.
    case someNoted
    /// "Among them, 1 connection was noted." Proposal.
    case oneNoted
    /// "Among them, 3 connections were noted as first contacts." Proposal.
    case someFirstContacts
    /// "Among them, 1 connection was noted as a first contact." Proposal.
    case oneFirstContact
    /// "Some apps that were online may not be listed here.": on a day shown by program, where a place had more users
    /// than the day names, or there are more places than it lists. Proposal.
    case someAppsNotListed

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .morePlaces:
            LocalizedStringResource(
                "And \(first) more places, not listed here.",
                comment: "Under the destinations list, of a day too big to list whole. The argument is a count."
            )
        case .morePlace:
            LocalizedStringResource(
                "And \(first) more place, not listed here.",
                comment: "Under the destinations list, of a day too big to list whole. The argument is 1."
            )
        case .anotherAccountsPlaces:
            LocalizedStringResource(
                "And \(first) more places of another account, not listed here.",
                comment: "Under the destinations list, of a day too big to list whole. The argument is a count."
            )
        case .anotherAccountsPlace:
            LocalizedStringResource(
                "And \(first) more place of another account, not listed here.",
                comment: "Under the destinations list, of a day too big to list whole. The argument is 1."
            )
        case .someStopped:
            LocalizedStringResource(
                "Among them, \(first) connections were stopped.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is a count (2 or more)."
            )
        case .oneStopped:
            LocalizedStringResource(
                "Among them, \(first) connection was stopped.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is 1."
            )
        case .someHeld:
            LocalizedStringResource(
                "Among them, \(first) connections are held.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is a count (2 or more)."
            )
        case .oneHeld:
            LocalizedStringResource(
                "Among them, \(first) connection is held.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is 1."
            )
        case .someHeldAnswerNotKnown:
            LocalizedStringResource(
                "Among them, \(first) connections were held, and their answers aren't known.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is a count (2 or more)."
            )
        case .oneHeldAnswerNotKnown:
            LocalizedStringResource(
                "Among them, \(first) connection was held, and its answer isn't known.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is 1."
            )
        case .someNoted:
            LocalizedStringResource(
                "Among them, \(first) connections were noted.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is a count (2 or more)."
            )
        case .oneNoted:
            LocalizedStringResource(
                "Among them, \(first) connection was noted.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is 1."
            )
        case .someFirstContacts:
            LocalizedStringResource(
                "Among them, \(first) connections were noted as first contacts.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is a count (2 or more)."
            )
        case .oneFirstContact:
            LocalizedStringResource(
                "Among them, \(first) connection was noted as a first contact.",
                comment: "After 'And 1,204 more places, not listed here.' The argument is 1."
            )
        case .someAppsNotListed:
            LocalizedStringResource(
                "Some apps that were online may not be listed here.",
                comment: "Under the list of apps that were online today, of a day too big to list whole."
            )
        }
    }
}
