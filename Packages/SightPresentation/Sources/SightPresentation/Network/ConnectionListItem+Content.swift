// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

public extension ConnectionListItem {
    /// A connection's row in the list beside the inspector (B10; views.md §15.8), from what `SightExplain` says of it,
    /// so that the row and the pane cannot disagree. `firstSeen` is when the connection was first seen.
    ///
    /// The far end is the host where a name is tied to the address or the address is this Mac's own, and otherwise the
    /// address: a column of "Name hidden" would not tell one connection from another. So another account's connection
    /// stands by its address alone (docs/decisions.md #62 a), and one with neither reads "Not known".
    init(_ content: InspectorContent, id: Identity, firstSeen: Date) {
        let path = content.path
        let end = path.host.isKnown ? path.host : path.address
        let remote: NetworkRow.Content = if !end.isKnown {
            .words
        } else if path.host.isKnown {
            path.host.title.holdsName ? .host : .words
        } else {
            .address
        }
        self.init(
            id: id,
            time: firstSeen,
            remote: ActivityCellText(end.title, style: Self.style(remote)),
            remoteContent: remote,
            verdict: ActivityTableRow.Verdict(path.verdict),
            verdictText: path.verdict.text
        )
    }
}
