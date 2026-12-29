// SPDX-License-Identifier: Apache-2.0

public extension SessionStreamAudit {
    /// One rule of the session stream's contract (`SessionSource`).
    enum Rule: Sendable, Hashable {
        /// A change or an end for a session the stream has not opened, or, in a resync, an end for one the reader did
        /// not hold going on.
        case notOpened
        /// An event for a session after its life was over: after its end, after an `opened` whose life was over, or
        /// after a resync left it out.
        case afterEnd
        /// A second `opened` for a session the reader holds, other than its one restatement in a resync, or a second
        /// in one run.
        case openedTwice
        /// A `changed` that changes nothing: only time moved.
        case heartbeat
        /// A `changed` whose session has ended (that is an `ended`), an `ended` whose session goes on, or a resync's
        /// `opened` restating a held session whose life is over (that is an `ended`).
        case lifeMismatch
        /// A fact a session keeps from its first report changed: its agent, its registry file, the session its root
        /// left, its first sighting, whether that was its start, its host, or the sessions its chain lists; or the
        /// program it was recognized by, except that a signature missing from it may be added; or a chain that said it
        /// may be incomplete reads complete again, or a host that had exited runs again.
        case firstSightChanged
        /// An `opened`, `changed` or `ended` after `notObserving` and before the gap that ends it: nothing is known
        /// of sessions until observing resumes.
        case eventWhileNotObserving
        /// A second `notObserving` before the gap that ends the first.
        case notObservingTwice
        /// The gap that ends `notObserving` does not start at the last moment observed it named.
        case gapNotFromLastObserved
        /// Inside a run, a session opened after one the run opened that names it among its bounds.
        case innerBeforeOuter
        /// Outside a run (the opening or a resync), a moment earlier than one the stream already reported, a gap's
        /// start and end included, or the latest moment a run carried.
        case timeWentBack(TimeCause)
        /// A run, the opening or a resync, not as the contract has it.
        case brokenResync(ResyncCause)
    }

    /// Which way a stream's times went back.
    enum TimeCause: String, Sendable, Hashable, CaseIterable {
        /// An event reports a moment earlier than an event before it.
        case eventBeforeEarlierEvent
        /// An event reports a moment before the end of a gap before it.
        case eventBeforeGapEnd
        /// A gap starts before a moment the stream already reported.
        case gapBeforeEarlierMoment
    }

    /// Which part of a run, the opening or a resync, is not as the contract has it.
    enum ResyncCause: String, Sendable, Hashable, CaseIterable {
        /// A `resynchronized` marker with no run to end.
        case markerWithoutResync
        /// A `changed` inside a run.
        case changeInResync
        /// A gap of another reason than `subscriberFellBehind` inside a run.
        case otherGapInResync
        /// A session restated as opened and ended in the same resync.
        case openedAndEnded
        /// A session event in a resync that reports a moment after the resync's own.
        case momentAfterResync
        /// More session events in one run than a reader's buffer holds, less the gap and the marker.
        case tooLarge
        /// A gap before a resync that does not start at the last moment the reader was given.
        case gapNotAtLastMoment
        /// A run still under way where the stream must have ended it: its marker never came (`finish()`).
        case runNotEnded
        /// A `notObserving` inside a run: it comes after the marker.
        case notObservingInRun
    }
}
