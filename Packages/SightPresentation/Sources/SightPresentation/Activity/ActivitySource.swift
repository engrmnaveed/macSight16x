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
/// `sessionStarts(moment)` gives the sessions that had started by that moment, so that a 4× row's detail strip names
/// the project of the burst's own session (`DetailFields`' Who; views.md §13.11), and so that the table has a row for
/// each start (§13.12). A source that has none gives none, and Who then names the actor alone.
///
/// `sensitiveReads(moment)` gives the reads of a thing a person keeps secret that had happened by that moment, each a
/// row of the 4× table (§13.12). A source that has none gives none.
public struct ActivitySource: Sendable {
    /// The inputs at a moment.
    let inputs: @Sendable (Date) -> [BurstGrouper.Input]

    /// The sessions that had started by a moment.
    let sessionStarts: @Sendable (Date) -> [SessionStart]

    /// The reads of a thing a person keeps secret that had happened by a moment.
    let sensitiveReads: @Sendable (Date) -> [SensitiveRead]

    /// Makes a source that reads the inputs at a moment, the sessions that had started by then and the reads that had
    /// happened by then.
    public init(
        inputs: @escaping @Sendable (Date) -> [BurstGrouper.Input],
        sessionStarts: @escaping @Sendable (Date) -> [SessionStart] = { _ in [] },
        sensitiveReads: @escaping @Sendable (Date) -> [SensitiveRead] = { _ in [] }
    ) {
        self.inputs = inputs
        self.sessionStarts = sessionStarts
        self.sensitiveReads = sensitiveReads
    }
}
