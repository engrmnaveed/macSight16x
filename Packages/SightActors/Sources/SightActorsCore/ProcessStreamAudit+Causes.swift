// SPDX-License-Identifier: Apache-2.0

public extension ProcessStreamAudit {
    /// One rule of the stream contract (`ProcessProvider`, `docs/engineering/architecture.md` §16.2).
    enum Rule: Sendable, Hashable {
        /// A change or an exit for a process the stream has not reported, or, in a resync, an exit for one the
        /// subscriber did not hold.
        case notAppeared
        /// An event for a process after the stream reported its exit, or after a resync left it out.
        case afterExit
        /// A second `appeared` for a running process, other than its one report in a resync.
        case appearedTwice
        /// An `exited` whose record has no exit, or an `appeared` or `changed` whose record has one.
        case exitMismatch
        /// A record first seen after it was last seen, or last seen after it exited.
        case timesOutOfOrder
        /// A record last seen earlier than the stream already reported for the same process.
        case lastSeenWentBack
        /// A fact the process keeps from its first report changed: `firstSeen`, `source` or `parent`.
        case firstSightChanged
        /// A `changed` that changes nothing but `lastSeen`.
        case heartbeat
        /// A record that names another provider, or claims more than the provider's capabilities allow.
        case contradictsCapabilities
        /// A process that appeared on a pid another running process still holds.
        case pidInUse
        /// Within one look of a provider with an interval, or within a run (the opening or a resync) whatever its
        /// moments, an event for a process after one for a process it is an ancestor of.
        case descendantFirst
        /// Outside a run (the opening or a resync), a moment earlier than one the stream already reported, a gap's
        /// start and end included, or the latest moment a run carried.
        case timeWentBack(TimeCause)
        /// More running processes than `ProviderStream.openRecordLimit`.
        case tooManyRunning
        /// A run, the opening or a resync, not as the contract has it.
        case brokenResync(ResyncCause)
        /// A `firstPassEnded` not as the contract has it.
        case firstPassEnded(FirstPassCause)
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
        /// A `changed` inside a run: in the opening, before its marker.
        case changeInResync
        /// A gap of another reason than `subscriberFellBehind` inside a run.
        case otherGapInResync
        /// A process reported running and exited in the same resync.
        case openAndEnded
        /// A record in a resync that reports a moment after the resync's own.
        case momentAfterResync
        /// More records in one resync than `ProviderStream.openRecordLimit`.
        case tooLarge
        /// A gap before a resync that does not start at the last moment the subscriber was given.
        case gapNotAtLastMoment
        /// A run still under way where the stream must have ended it: its marker never came (`finish()`).
        case runNotEnded
    }

    /// Which way a `firstPassEnded` breaks the contract. Its moment going back is `timeWentBack`.
    enum FirstPassCause: String, Sendable, Hashable, CaseIterable {
        /// One inside a run: the opening, before its marker, or a resync.
        case insideRun
        /// A second one with no resync since the first.
        case toldTwice
        /// From a provider with an interval, an event of its look after it.
        case eventOfItsLookAfterIt
        /// After the marker of a resync, another event before it is told again, though it was told before the resync.
        case notToldAgain
    }
}
