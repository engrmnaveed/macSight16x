// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a flow value was refused. Each case is a rule the store holds too, by a CHECK or, where a CHECK cannot reach,
/// by its writer (store.md §15.4), so a value the types accept is one the tables accept.
public enum FlowValueRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// A time that is not a finite number. The store keeps times as numbers, and one that is not cannot be ordered.
    case timeNotFinite
    /// The last sighting is before the first.
    case lastSeenBeforeFirstSeen
    /// The end is before the last sighting.
    case endBeforeLastSeen
    /// An end placed inside a gap says it is exact. Inside a gap the end is known no better than the gap.
    case exactEndInsideGap
    /// An end placed inside a gap carries byte counts. Its final counts are not known; a last count is never kept as
    /// final.
    case bytesWithEndInsideGap
    /// A byte count past what the store's signed integers hold, which it would read back as a negative number.
    case bytesTooLarge
    /// The connection's two ends and its host name disagree on whether they were kept: all three are, or none.
    case farEndPartlyKept
    /// The destination key is not the one the far end gives: the not-kept key exactly when the far end was not kept.
    case destinationDisagreesWithFarEnd
    /// The first contact disagrees with the far end: both answers are not known, for the reason "not kept", exactly
    /// when the far end was not kept. No contact names a destination Sight did not keep.
    case firstContactDisagreesWithFarEnd
    /// New for this Mac but not new for the actor that made the connection.
    case newForMacNotForActor
    /// A stored code, kind or flag that no case of the type has. A decoder never guesses.
    case unknownCode
    /// A fact stored with both a value and a reason, or with neither.
    case valueAndReasonDisagree
    /// A key's bytes that do not fit its kind: the wrong length, text that is not UTF-8, a host that does not follow
    /// the one rule, or a form the rule never writes.
    case malformedKey
    /// An actor's kind, or its fallback name, that does not fit its key's kind.
    case kindDoesNotFitKey
    /// The session facts of an attribution disagree: a session with no chain or root state, one of those with no
    /// session, a session whose agent is not the actor's, or an agent with no session.
    case sessionDisagrees
    /// The strength does not fit the actor: none exactly when nothing is known, remembered only for a session.
    case strengthDoesNotFitActor
    /// The join flags contradict each other or the answer: provisional and revised at once, or a lost session beside an
    /// answer that names one.
    case joinFlagsDisagree
    /// The tool is named by the process, and no process name is known.
    case toolWithoutName
    /// The process facts are about another process than the connection's.
    case processDisagrees
    /// A revision that is not marked revised, or is still provisional.
    case revisionNotMarked
    /// A run's time before the run started.
    case beforeRunStarted
    /// A last sighting written for an end inside a gap that comes after the gap's start.
    case lastSeenAfterGapStart
    /// A count's maximum below its latest value, or a known latest value with no maximum.
    case maximumBelowLatest
    /// An interval that is not at least one millisecond, the unit the store keeps it in.
    case intervalNotPositive
    /// A minute that is not the Unix seconds of a whole minute.
    case notOnBoundary
    /// A revision below 1: the store's revisions start at 1.
    case revisionNotPositive
    /// A process identifier below zero.
    case negativeProcessID
    /// An end inside a gap of a reason that never ends a connection: only a start's `notRunning` gap and a resync's
    /// `subscriberFellBehind` do.
    case gapCannotEndFlow
    /// A gap whose end is before its start: the two times came from a clock that went back.
    case gapEndsBeforeItStarts
    /// An end inside a gap whose counts are "not kept": they are not known because nobody counted them, never because
    /// Sight dropped them.
    case bytesReasonDoesNotFit
    /// A session said to have been started inside itself.
    case sessionInsideItself
    /// A session's project with neither an identifier nor a path.
    case projectIsEmpty
    /// The name of a session's host that may have been cut. The store keeps no mark beside it, and a cut name would
    /// read as the whole one, so it is not known instead.
    case hostNameCut
}
