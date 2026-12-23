// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The names of the two groups of the destinations list that are the list's own (B9's Category column; `WordsKey` says
/// how they are looked up). The knowledge base's categories and "Unrecognized" are `CategoryWord`'s, and "This Mac" and
/// "Not kept" are `RowKey`'s, one key wherever they are shown.
///
/// Both are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerGroupKey: WordsKey {
    /// "Other services": a service in a category this version has no word for. Proposal.
    case otherServices
    /// "Browsers": the row that stands for every place a browser reached. Proposal (`../decisions.md` #98).
    case browsers

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .otherServices:
            LocalizedStringResource(
                "Other services",
                comment: "Category of destinations: a recognized service of a kind this version has no name for."
            )
        case .browsers:
            LocalizedStringResource(
                "Browsers",
                comment: "Category of the one row for browsers' connections, whose destinations Sight doesn't keep."
            )
        }
    }
}
