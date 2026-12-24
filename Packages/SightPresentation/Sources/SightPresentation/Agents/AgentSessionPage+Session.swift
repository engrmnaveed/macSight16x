// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightUI

// The parts of a session's page from SightExplain's, one to one (views.md §14.11): nothing here words, counts or
// leaves out anything of its own.

extension AgentSessionSummary {
    /// The sentence from its two readings, as a cell of the list is made (`AgentWords`).
    init(_ sentence: Sentence) {
        let styled = sentence.reading(.styled)
        self.init(
            text: styled.text,
            names: styled.names.map { ActivityLine.offsets(of: $0.range, in: styled.text) },
            spoken: sentence.reading(.plain).text
        )
    }
}

extension AgentSessionRow {
    /// The row of one of the session's places.
    init(_ row: SessionPlaceRow, id: NetworkRow.Identity) {
        let content = NetworkRow.Content(row.title.content)
        self.init(
            id: id,
            group: NetworkGroup(row.group),
            name: NetworkRow.cell(row.title, style: content == .words ? .body : .dataSmall),
            content: content,
            detail: row.detail.map { NetworkRow.cell($0, style: .body) },
            status: NetworkStatus(row.status),
            statusText: row.status.text,
            amount: row.amount.text
        )
    }
}

extension AgentSessionLedger.Columns {
    /// A column for each thing the session's day can know, and none for what no source of it can.
    init(_ knowledge: DayKnowledge) {
        self.init(category: knowledge.names, status: knowledge.decisions, amount: knowledge.amounts)
    }
}

extension AgentSessionLedger.Title {
    /// Talk is seen where a source says what a connection carries, by which the sentence goes too
    /// (`DayKnowledge.amounts`).
    init(_ knowledge: DayKnowledge) {
        self = knowledge.amounts ? .talkedTo : .connectedTo
    }
}

extension NetworkGroup {
    /// The group a row of a session's page is in, with its name.
    init(_ group: SessionGroup) {
        switch group {
        case let .ledger(group): self.init(group)
        case .notNamed: self.init(kind: .notNamed, title: group.title)
        }
    }
}

extension AgentSessionTimeline.Measure {
    /// One to one.
    init(_ measure: SessionTraffic.Measure) {
        switch measure {
        case .data: self = .data
        case .connections: self = .connections
        }
    }
}

extension AgentSessionTimeline.Bar {
    /// A slice of the Network lane.
    init(_ slice: SessionTraffic.Slice) {
        self.init(start: slice.start, end: slice.end, amount: Amount(slice.amount))
    }
}

extension AgentSessionTimeline.Bar.Amount {
    /// One to one, a count past what the view takes as the least it was.
    init(_ amount: SessionTraffic.Amount) {
        switch amount {
        case let .exact(count): self = Int64(exactly: count).map(Self.exact) ?? .atLeast(.max)
        case let .atLeast(count): self = .atLeast(Int64(clamping: count))
        case .notKnown: self = .notKnown
        }
    }
}

extension AgentSessionTimeline.Mark {
    /// What stood out, with its sentence as VoiceOver reads it.
    init(_ mark: SessionMark) {
        self.init(
            notice: ActivityLine.Notice(mark.notice),
            time: mark.time,
            spoken: mark.sentence.reading(.plain).text
        )
    }
}
