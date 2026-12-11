// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for a name only the program gave, which a sentence at 16× may show as a claim and never as where the
/// connection went (the lead's ruling L7 on M2-10; `WordsKey` says how they are looked up). Both follow the copy
/// guide's own words for such a name (§5, "Why a name is hidden"; ruling R8), which always say "may".
enum ClaimKey: WordsKey {
    /// "Its first connection sent the name api.example.com, which Sight can't confirm."
    case claim
    /// "Its first connection sent the name api.example.com with Encrypted Client Hello, so it may stand in for the real
    /// one."
    case claimMayBeCover

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .claim:
            LocalizedStringResource(
                "Its first connection sent the name \(first), which Sight can't confirm.",
                comment: "A name only the program gave (16×). The argument is the name."
            )
        case .claimMayBeCover:
            LocalizedStringResource(
                """
                Its first connection sent the name \(first) with Encrypted Client Hello, \
                so it may stand in for the real one.
                """,
                comment: "A name only the program gave, beside Encrypted Client Hello (16×). The argument is the name."
            )
        }
    }
}
