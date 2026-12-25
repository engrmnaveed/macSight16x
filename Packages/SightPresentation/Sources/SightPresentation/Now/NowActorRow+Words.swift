// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension NowActorRow {
    /// A row of the Now page from its words, which are `SightExplain`'s and are taken whole.
    init(_ row: ActiveRunRow, id: AgentRow.Identity) {
        self.init(
            id: id,
            kind: row.listed.run.subject.isBot ? .bot : .agent,
            name: AgentWords(row.name),
            project: row.project.map(AgentWords.init),
            length: row.length?.text,
            line: row.line.map(AgentWords.init),
            places: row.places.map(AgentWords.init)
        )
    }
}
