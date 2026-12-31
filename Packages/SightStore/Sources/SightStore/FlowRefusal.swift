// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A rule of the flow tables that no CHECK can hold, because it needs another row or a row's history, and that a change
/// broke (store.md §15.4 and §15.7). The whole batch is then refused, as when a CHECK refuses it.
///
/// Each case is one of the store's own fixed words, with nothing observed in it, so the log can name it in the clear.
enum FlowRefusal: Error, PubliclyLoggable, Hashable, CaseIterable {
    /// Demo mode's records are never stored.
    case demoSource
    /// Only losses of the reader or recorder may pass through the hold.
    case notRecorderLoss
    /// The batch names a run the store does not have.
    case unknownRun
    /// A latest look for a provider with exact times, which has none.
    case lookWithExactTimes
    /// A fact the run's coverage table does not allow.
    case outsideCoverage
    /// A record that says it ended inside a gap: only `FlowChange.endedInsideGap`, which names the gap, may say so.
    case endInsideGapWithoutGap
    /// A change of a connection the store has no open row for, nor, for a revision that does not keep the far end, an
    /// ended one whose answer is still provisional.
    case noOpenRow
    /// A record that would change what a row's first write fixed: either end or the host, or whether they are kept.
    case farEndWouldChange
    /// Counts unknown for another reason than the run's coverage gives.
    case bytesReasonOutsideCoverage
    /// A revision of an answer that is not provisional.
    case notProvisional
    /// A revision about another process than the connection's.
    case otherProcess
    /// A far end that a browser's place on the list covers, or may, by the program that connected and by whom it
    /// connected for: a first record that has one, or a revision that would keep one.
    case browserFarEnd
    /// A far end in an agent's or a bot's session that is a listed browser's, or that is not known to be none, by the
    /// program the session's row has. Told apart from an app's, since another rule of the pipeline let it through.
    case sessionFarEnd
    /// A far end of a connection whose answer names no session and may have lost one, which may have been a browser's.
    case lostSessionFarEnd
    /// A run or a batch before the store was told which browsers there are. Unlike the others it is taken later.
    case browsersNotNamed
}
