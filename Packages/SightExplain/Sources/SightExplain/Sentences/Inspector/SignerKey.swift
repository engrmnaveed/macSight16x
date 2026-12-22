// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the connection inspector says of a program's signature (B10's Signed by; `WordsKey` says how they are looked
/// up). B10 has "Apple (Software Signing)", a certificate's name that no source gives, so all of these are proposals,
/// for the owner's batch (the lead's ruling Q10 on M2-13; `docs/engineering/views.md` §15.7).
enum SignerKey: WordsKey {
    /// "Apple, as part of macOS". Proposal.
    case partOfMacOS
    /// "Team EXAMPLETM1", the team of a signature that leads to Apple. Proposal.
    case team
    /// "The program calls itself com.example.tool.", the identifier of a signature that leads to Apple: a name its
    /// maker chose, never who signed. Proposal.
    case callsItself
    /// "No one", an ad hoc signature. Proposal.
    case noOne
    /// "It's signed ad hoc, which names no one." Proposal.
    case adHocWhy
    /// "No valid signature". Proposal.
    case notValid
    /// "Not checked". Proposal.
    case notChecked
    /// "Not confirmed", an intact signature that was not shown to lead to Apple. Proposal.
    case notConfirmed
    /// "Its signature names team EXAMPLETM1, which Sight can't confirm." Proposal, after `ClaimKey`'s words.
    case claimsTeam
    /// "Its signature names com.example.tool, which Sight can't confirm." Proposal, after `ClaimKey`'s words.
    case claimsIdentifier

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .partOfMacOS:
            LocalizedStringResource("Apple, as part of macOS", comment: "Inspector (16×), Signed by.")
        case .team:
            LocalizedStringResource(
                "Team \(first)",
                comment: "Inspector (16×), Signed by. The argument is a developer team's identifier."
            )
        case .callsItself:
            LocalizedStringResource(
                "The program calls itself \(first).",
                comment: "Inspector (16×), under Signed by. The argument is an identifier the program's maker chose."
            )
        case .noOne:
            LocalizedStringResource("No one", comment: "Inspector (16×), Signed by: the signature names nobody.")
        case .adHocWhy:
            LocalizedStringResource(
                "It's signed ad hoc, which names no one.",
                comment: "Inspector (16×), under 'No one'. 'Ad hoc' is the name of a kind of signature."
            )
        case .notValid:
            LocalizedStringResource("No valid signature", comment: "Inspector (16×), Signed by.")
        case .notChecked:
            LocalizedStringResource("Not checked", comment: "Inspector (16×), Signed by: Sight did not check it.")
        case .notConfirmed:
            LocalizedStringResource(
                "Not confirmed",
                comment: "Inspector (16×), Signed by: the signature is intact, and who made it is not confirmed."
            )
        case .claimsTeam:
            LocalizedStringResource(
                "Its signature names team \(first), which Sight can't confirm.",
                comment: "Inspector (16×), under Signed by. The argument is a developer team's identifier."
            )
        case .claimsIdentifier:
            LocalizedStringResource(
                "Its signature names \(first), which Sight can't confirm.",
                comment: "Inspector (16×), under Signed by. The argument is a program's identifier."
            )
        }
    }
}
