// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension GlanceActorRow {
    /// A row of Glance from its words, which are `SightExplain`'s and are taken whole.
    init(_ row: ActiveRunRow, id: AgentRow.Identity) {
        self.init(
            id: id,
            kind: row.listed.run.subject.isBot ? .bot : .agent,
            name: AgentWords(row.name),
            project: row.project.map(AgentWords.init),
            line: row.line.map(AgentWords.init),
            opens: row.opens.map { Disclosure(show: AgentWords($0.show), hide: AgentWords($0.hide)) }
        )
    }
}

extension GlanceOnline {
    /// The line for what else is online, and the programs it counts.
    init(_ online: AlsoOnline) {
        self.init(
            line: online.line.text,
            programs: online.programs.map {
                Program(name: AgentWords($0.name), detail: $0.detail?.text, hasAgentInside: $0.hasAgentInside)
            },
            more: online.more?.text
        )
    }
}

extension GlancePlaces {
    /// What an open row shows.
    init(_ places: TopPlaces) {
        self.init(
            rows: places.rows.map(GlancePlaceRow.init),
            more: places.more?.text,
            period: places.period?.text
        )
    }
}

extension GlancePlaceRow {
    /// A place of an open row. Its host or address is drawn as the destinations card draws one, a step smaller where
    /// it goes with a name.
    init(_ row: TopPlaceRow) {
        let title = NetworkRow.Content(row.title.content)
        let detail = row.detail.map { NetworkRow.Content($0.content) } ?? .words
        self.init(
            title: ActivityCellText(row.title.sentence, style: title == .words ? .body : .data),
            titleContent: title,
            detail: row.detail.map { ActivityCellText($0.sentence, style: detail == .words ? .caption : .dataSmall) },
            detailContent: detail,
            received: row.received,
            sent: row.sent,
            spokenAmounts: row.spoken
        )
    }
}
