// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension NetworkProgramRow {
    /// The card's row of one of the day's programs (views.md §15.9), from its words. Every word is `SightExplain`'s and
    /// is taken whole: nothing here words, counts or leaves out anything of its own.
    init(_ row: ProgramRow, id: NetworkRow.Identity) {
        self.init(
            id: id,
            actor: ActivityLine.Actor(row.kind),
            name: ActivityCellText(row.name),
            hasAgentInside: row.hasAgentInside,
            title: row.title?.text,
            lines: row.lines.map(Line.init),
            linesWhenClosed: row.linesWhenClosed,
            moreWhenClosed: row.moreWhenClosed?.text,
            moreWhenOpened: row.moreWhenOpened?.text,
            notes: row.notes.map(\.text),
            lastSeen: row.lastSeen
        )
    }
}

extension NetworkProgramRow.Line {
    /// One of the program's places, from its words: a host and an address in the data type.
    init(_ line: ProgramRow.Line) {
        let content = NetworkRow.Content(line.place.content)
        self.init(
            text: NetworkRow.cell(line.place, style: content == .words ? .body : .data),
            content: content,
            network: line.network?.text
        )
    }
}

extension NetworkThisMacRow {
    /// The row of what never left this Mac, from its words.
    init(_ row: ThisMacRow) {
        self.init(
            title: row.title.text,
            users: ActivityCellText(row.users.text),
            spoken: row.sentence.text,
            lastSeen: row.lastSeen
        )
    }
}
