// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words under a folded destinations list (B9): how many more places "Show all" adds, and the button (`WordsKey`
/// says how they are looked up; `LedgerFold` which are said).
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerFoldKey: WordsKey {
    /// "29 more services, all in scope or allowed." (B9).
    case moreServicesCalm
    /// "1 more service, in scope or allowed." Proposal.
    case moreServiceCalm
    /// "12 more addresses, all in scope or allowed." Proposal.
    case moreAddressesCalm
    /// "1 more address, in scope or allowed." Proposal.
    case moreAddressCalm
    /// "16 more services.": where not every one is in scope or allowed. Proposal.
    case moreServices
    /// "1 more service." Proposal.
    case moreService
    /// "202 more addresses." Proposal.
    case moreAddresses
    /// "1 more address." Proposal.
    case moreAddress
    /// "Show all 41" (B9).
    case showAll

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .moreServicesCalm:
            LocalizedStringResource(
                "\(first) more services, all in scope or allowed.",
                comment: "Beside 'Show all': how many more there are (2 or more)."
            )
        case .moreServiceCalm:
            LocalizedStringResource(
                "\(first) more service, in scope or allowed.",
                comment: "Beside 'Show all': one more. The argument is 1."
            )
        case .moreAddressesCalm:
            LocalizedStringResource(
                "\(first) more addresses, all in scope or allowed.",
                comment: "Beside 'Show all': how many more there are (2 or more), none with a name."
            )
        case .moreAddressCalm:
            LocalizedStringResource(
                "\(first) more address, in scope or allowed.",
                comment: "Beside 'Show all': one more, with no name. The argument is 1."
            )
        case .moreServices:
            LocalizedStringResource("\(first) more services.", comment: "Beside 'Show all': how many more (2 or more).")
        case .moreService:
            LocalizedStringResource(
                "\(first) more service.",
                comment: "Beside 'Show all': one more. The argument is 1."
            )
        case .moreAddresses:
            LocalizedStringResource(
                "\(first) more addresses.",
                comment: "Beside 'Show all': how many more (2 or more), none with a name."
            )
        case .moreAddress:
            LocalizedStringResource(
                "\(first) more address.",
                comment: "Beside 'Show all': one more, with no name. The argument is 1."
            )
        case .showAll:
            LocalizedStringResource(
                "Show all \(first)",
                comment: "Button under the destinations list. The argument is how many rows there are in all."
            )
        }
    }
}
