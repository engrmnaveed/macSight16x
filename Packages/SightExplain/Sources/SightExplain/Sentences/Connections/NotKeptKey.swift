// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a line whose destination is not kept, at 1× and 16×, and in its row at 4× (`WordsKey` says how they are
/// looked up): the words `FlowingKey`, `FlowingRowKey` and the neutral families already have, with the destination left
/// out. None says who opened the connections, so one set serves both families.
///
/// They are the guide's and B4's words less their destination, which the guide has no sentence for: all are proposals,
/// listed in `docs/engineering/views.md` §12.10.
enum NotKeptKey: WordsKey {
    /// "Safari sent 2.1 MB." (copy guide §3, Sent / received, less "to {Service}"). Proposal.
    case sent
    /// "Safari received 11 MB." (§3, Sent / received, less "from {Service}"). Proposal.
    case received
    /// "Safari sent 1.2 MB and received 3.4 MB.": both, the smaller at least a tenth of the larger. Proposal, after
    /// `FlowingKey.sentToAndReceived`.
    case sentAndReceived
    /// "Safari had 3 connections. Nothing was sent or received." Proposal, after `NeutralKey.hadNothingSentOrReceived`.
    case nothing
    /// "Sent data" (B4's "Sent data to GitHub", less its destination, which the row's column has). Proposal.
    case sentRow
    /// "Received data" (B4's "Received data from GitHub", the same). Proposal.
    case receivedRow
    /// "Exchanged data". Proposal, after `FlowingRowKey.exchangedData`.
    case exchangedRow
    /// "Had 3 connections, nothing sent or received". Proposal, after `NeutralRowKey.hadNothingSentOrReceived`.
    case nothingRow

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .sent:
            LocalizedStringResource(
                "\(first) sent \(second).",
                comment: "Data sent (1×), when Sight doesn't keep where. Args: the actor, a size."
            )
        case .received:
            LocalizedStringResource(
                "\(first) received \(second).",
                comment: "Data received (1×), when Sight doesn't keep from where. Args: the actor, a size."
            )
        case .sentAndReceived:
            LocalizedStringResource(
                "\(first) sent \(second) and received \(third).",
                comment: "Data sent and received (1×), when Sight doesn't keep where. Args: the actor, a size, a size."
            )
        case .nothing:
            LocalizedStringResource(
                "\(first) had \(second). Nothing was sent or received.",
                comment: "Connections that carried nothing (1×), when Sight doesn't keep where. Args: actor, a count."
            )
        case .sentRow:
            LocalizedStringResource("Sent data", comment: "Row (4×), when Sight doesn't keep where.")
        case .receivedRow:
            LocalizedStringResource("Received data", comment: "Row (4×), when Sight doesn't keep from where.")
        case .exchangedRow:
            LocalizedStringResource(
                "Exchanged data",
                comment: "Row (4×). Data went both ways, when Sight doesn't keep where."
            )
        case .nothingRow:
            LocalizedStringResource(
                "Had \(first), nothing sent or received",
                comment: "Row (4×), when Sight doesn't keep where. The argument is a count ('3 connections')."
            )
        }
    }
}
