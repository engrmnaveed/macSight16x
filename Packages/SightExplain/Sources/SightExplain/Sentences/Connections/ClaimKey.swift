// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for a name only the program gave, which a sentence at 16× may show as a claim and never as where the
/// connection went (the lead's ruling L7 on M2-10; `WordsKey` says how they are looked up). Both are proposals.
enum ClaimKey: WordsKey {
    /// "Its first connection named api.example.com, which Sight can't confirm."
    case claim
    /// "Its first connection named api.example.com beside Encrypted Client Hello, so the name may stand in for a hidden
    /// one.", after copy guide §5's words for such a name, which always say "may".
    case claimMayBeCover

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .claim:
            LocalizedStringResource(
                "Its first connection named \(first), which Sight can't confirm.",
                comment: "A name only the program gave (16×). The argument is the name."
            )
        case .claimMayBeCover:
            LocalizedStringResource(
                """
                Its first connection named \(first) beside Encrypted Client Hello, \
                so the name may stand in for a hidden one.
                """,
                comment: "A name only the program gave, beside Encrypted Client Hello (16×). The argument is the name."
            )
        }
    }
}
