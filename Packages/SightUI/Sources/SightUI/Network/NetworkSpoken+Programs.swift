// SPDX-License-Identifier: Apache-2.0

import Foundation

extension NetworkSpoken {
    /// A program's row, as one element: its name, then what the Address column shows of it and when it was last seen
    /// ("Claude Code, Address 38 addresses, 203.0.113.214, 203.0.113.211, 36 more addresses, Last seen Now"), and for a
    /// row that opens whether it is open. An open row leaves out how many more there are and what is not kept: both are
    /// read under it, after the addresses it opened. An app with an agent inside has the mark's words after its name.
    static func program(_ row: NetworkProgramRow, isOpen: Bool) -> SpokenElement {
        let shown = [row.title].compactMap(\.self) + row.lines.prefix(row.linesWhenClosed).map(place)
            + (isOpen ? [] : [row.moreWhenClosed].compactMap(\.self) + row.notes)
        let words = [row.name.spoken] + (row.hasAgentInside ? [AgentInsideText.mark] : []) + [
            NetworkText.labelled(NetworkText.columnAddress, VitalsText.listing(shown)),
            NetworkText.labelled(NetworkText.columnLastSeen, row.lastSeen),
        ]
        let state = isOpen ? AgentsText.expanded : AgentsText.collapsed
        return SpokenElement(label: VitalsText.listing(words), value: row.isExpandable ? state : "")
    }

    /// One place of a program, with what its address says of itself: "192.168.1.20, On a private network".
    static func place(_ line: NetworkProgramRow.Line) -> String {
        VitalsText.listing([line.text.spoken, line.network].compactMap(\.self))
    }

    /// The row of what never left this Mac, in sentences: "This Mac only. Claude Code, Mail, and 3 more connected to a
    /// program on this Mac. Last seen Now." Its names stand where the other rows have addresses, so they are read with
    /// no column's title.
    static func thisMac(_ row: NetworkThisMacRow) -> SpokenElement {
        let lastSeen = NetworkText.labelled(NetworkText.columnLastSeen, row.lastSeen)
        return SpokenElement(label: [
            VitalsText.sentences([row.title]), row.spoken, VitalsText.sentences([lastSeen]),
        ].joined(separator: " "))
    }
}
