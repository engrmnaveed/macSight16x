// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

extension ActivityTableRow {
    /// The 4× row of an event that is not a connection (B4; views.md §13.12), from `EventRow`'s words: the Actor
    /// column and its phrase, "—" in Destination, Sent and Received, "Not a connection", and a strip of Who and the
    /// event's sentence alone. Every word is `SightExplain`'s; the identity is the event's own (`ActivityWording`
    /// gives each event one that no burst has), and the mark is of the row's own kind. `isToTheSecond` says whether
    /// `time` may be told with its seconds, here and in the event's line at 1×.
    ///
    /// Made where it is worded, off the main actor, once for each event.
    init(_ row: EventRow, id: ActivityLine.Identity, time: Date, isToTheSecond: Bool) {
        let actor = ActivityLine.Actor(row.kind)
        self.init(
            id: id,
            actor: actor,
            time: time,
            notice: nil,
            who: ActivityCellText(row.actor),
            what: ActivityCellText(row.what),
            destination: ActivityCellText(row.destination),
            destinationDetail: nil,
            sent: ActivityAmount(kind: .noValue, text: row.amount, bytes: nil),
            received: ActivityAmount(kind: .noValue, text: row.amount, bytes: nil),
            verdict: Verdict(row.verdict),
            verdictText: row.verdict.text,
            detail: ActivityDetail(
                sentence: ActivityLine(
                    id: id, actor: actor, sentence: row.sentence, time: time, notice: nil, isToTheSecond: isToTheSecond
                ),
                who: ActivityCellText(row.who)
            ),
            isToTheSecond: isToTheSecond
        )
    }
}
