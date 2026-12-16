// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension ActivityTableRow {
    /// The 4× row of a burst (B4; views.md §13.10), from its line at 4× and its `ConnectionRow`, or `nil` where the
    /// burst has no row, which is exactly where it has no 1× sentence (a flowing or stopped burst left with no
    /// connection; views.md §13.7). Made where it is worded, off the main actor.
    ///
    /// Every word and number comes from `SightExplain`: the time and notice are the line's, the Actor column is
    /// `Sentence.connectionActor`, What happened is the line's sentence at 4×, and the other cells are the
    /// `ConnectionRow`'s. Each cell keeps both readings and the places of its names (`ActivityCellText`).
    ///
    /// The row has no session start yet, so the detail strip's Who would have no project: the strip and the session
    /// starts are the next piece's (P7b), which passes the burst's own `SessionStart` here.
    init?(_ line: ConnectionLine, burst: Burst, context: SentenceContext) {
        guard let cells = ConnectionRow(burst, session: nil, context: context) else { return nil }
        self.init(
            id: ActivityLine.Identity(burst.id.serial),
            actor: ActivityLine.Actor(burst.subject.kind),
            time: line.time,
            notice: line.notice.map(ActivityLine.Notice.init),
            who: ActivityCellText(Sentence.connectionActor(burst, context: context)),
            what: ActivityCellText(line.sentence),
            destination: ActivityCellText(cells.destination.title),
            destinationDetail: cells.destination.detail.map { ActivityCellText($0, style: .dataSmall) },
            sent: ActivityAmount(cells.sent),
            received: ActivityAmount(cells.received),
            verdict: Verdict(cells.verdict),
            verdictText: cells.verdict.text
        )
    }
}

extension ActivityCellText {
    /// A cell's words from a sentence's two readings: the styled reading's text with its names' places, to draw, and
    /// the plain reading's text, for VoiceOver. The places are the reading's own, never found by searching the text.
    init(_ sentence: Sentence, style: Style = .body) {
        let styled = sentence.reading(.styled)
        self.init(
            text: styled.text,
            names: styled.names.map { ActivityLine.offsets(of: $0.range, in: styled.text) },
            spoken: sentence.reading(.plain).text,
            style: style
        )
    }
}

extension ActivityAmount {
    /// An amount cell as `SightExplain` made it: its words, its kind and its number, never read from the words.
    init(_ cell: AmountCell) {
        let kind: Kind = switch cell.kind {
        case .exact: .exact
        case .atLeast: .atLeast
        case .notKnownYet: .notKnownYet
        case .notKnown: .notKnown
        }
        self.init(kind: kind, text: cell.text, bytes: cell.bytes)
    }
}

extension ActivityTableRow.Verdict {
    /// The verdict a row's word says.
    init(_ word: VerdictWord) {
        self = switch word {
        case .inScope: .inScope
        case .allowed: .allowed
        case .new: .new
        case .noted: .noted
        case .held: .held
        case .heldAnswerNotKnown: .heldAnswerNotKnown
        case .stopped: .stopped
        case .stoppedByYou: .stoppedByYou
        case .notAConnection: .notAConnection
        case .notDecided: .notDecided
        }
    }
}
