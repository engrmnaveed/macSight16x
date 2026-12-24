// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// Where the activity timeline reads its inputs from: demo mode's sample day now (`DemoActivity`), the store once
/// live mode has a source of connections (M2-07).
///
/// `inputs(moment)` gives the grouper's inputs as a store that had read the connection stream from the start of the day
/// would give them at that moment: each change the stream reported by then, in the stream's order, then a watermark.
/// A later moment's changes begin with an earlier one's, so the feed applies only those it has not applied; a moment
/// that gives fewer changes than were applied (the clock set back) starts the grouping again.
///
/// `sessionStarts(moment)` gives the sessions that had started by that moment, each a line at 1× (views.md §13.13) and
/// a row of the 4× table (§13.12), where a row's detail strip also names the project of the burst's own session from
/// them (`DetailFields`' Who; §13.11). A source that has none gives none, and Who then names the actor alone.
///
/// `sensitiveReads(moment)` gives the reads of a thing a person keeps secret that had happened by that moment, each a
/// line at 1× and a row of the 4× table. A source that has none gives none.
///
/// `isOwnProcessesOnly` says that the connections are the person's own processes' and no others', as a sampling
/// provider's are (`LedgerInputs.isOwnProcessesOnly`, which says it of the same day to Network). The page then says
/// whose it covers. It has no default: every source says which it is, and one that forgets does not compile.
public struct ActivitySource: Sendable {
    /// The inputs at a moment.
    let inputs: @Sendable (Date) -> [BurstGrouper.Input]

    /// The sessions that had started by a moment.
    let sessionStarts: @Sendable (Date) -> [SessionStart]

    /// The reads of a thing a person keeps secret that had happened by a moment.
    let sensitiveReads: @Sendable (Date) -> [SensitiveRead]

    /// Whether the connections are only those of the person's own processes.
    let isOwnProcessesOnly: Bool

    /// Makes a source that reads the inputs at a moment, the sessions that had started by then and the reads that had
    /// happened by then.
    public init(
        isOwnProcessesOnly: Bool,
        inputs: @escaping @Sendable (Date) -> [BurstGrouper.Input],
        sessionStarts: @escaping @Sendable (Date) -> [SessionStart] = { _ in [] },
        sensitiveReads: @escaping @Sendable (Date) -> [SensitiveRead] = { _ in [] }
    ) {
        self.isOwnProcessesOnly = isOwnProcessesOnly
        self.inputs = inputs
        self.sessionStarts = sessionStarts
        self.sensitiveReads = sensitiveReads
    }
}
