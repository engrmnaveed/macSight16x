// SPDX-License-Identifier: Apache-2.0

public extension ConnectionStreamAudit {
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
        /// An `updated` inside a run: in the opening, before its marker.
        case changeInResync
        /// A gap of another reason than `subscriberFellBehind` inside a run.
        case otherGapInResync
        /// A connection reported open and ended in the same resync.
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

    /// Which way a record's `sighted` breaks the contract.
    enum SightingCause: String, Sendable, Hashable, CaseIterable {
        /// A record with no `sighted` from a provider that looks at intervals.
        case missing
        /// A record with a `sighted` from a provider with exact times, which has no looks to see it.
        case withoutLooks
        /// An `appeared` outside a run, the opening or a resync, that is not sighted: a connection is first reported
        /// by a look that sees it.
        case appearedNotSighted
    }
}
