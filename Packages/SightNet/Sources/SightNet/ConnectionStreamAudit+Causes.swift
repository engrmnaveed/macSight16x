// SPDX-License-Identifier: Apache-2.0

public extension ConnectionStreamAudit {
    /// One rule of the stream contract (`ConnectionProvider`, `docs/engineering/architecture.md` §16.2).
    enum Rule: Sendable, Hashable {
        /// An update or an end for a connection the stream has not reported, or, in a resync, an end for one the
        /// subscriber did not hold.
        case notAppeared
        /// An event for a connection after the stream reported its end, or after a resync left it out.
        case afterEnd
        /// A second `appeared` for an open connection, other than its one report in a resync.
        case appearedTwice
        /// An `ended` whose record has no end, or an `appeared` or `updated` whose record has one.
        case endMismatch
        /// A record first seen after it was last seen, or last seen after it ended.
        case timesOutOfOrder
        /// A record last seen earlier than the stream already reported for the same connection.
        case lastSeenWentBack
        /// A fact the connection keeps from its first report changed: `firstSeen`, `firstSeenIsStart`, `source`,
        /// `process`, `transport` or `direction`.
        case firstSightChanged
        /// An `updated` that changes nothing but `lastSeen`.
        case heartbeat
        /// A record that names another provider, or claims more than the provider's capabilities allow.
        case contradictsCapabilities
        /// Outside a run (the opening or a resync), a moment earlier than one the stream already reported, a gap's
        /// start and end included, or the latest moment a run carried.
        case timeWentBack(TimeCause)
        /// More open connections than `ProviderStream.openRecordLimit`.
        case tooManyOpen
        /// A run, the opening or a resync, not as the contract has it.
        case brokenResync(ResyncCause)
        /// A record's `sighted` not as the contract has it.
        case sighting(SightingCause)
        /// A `lookedAt` not as the contract has it.
        case looked(LookedCause)
    }

    /// One event that breaks one rule.
    struct Violation: Sendable, Hashable {
        /// The event's position in the stream, counted from zero.
        public let index: Int
        /// The rule it breaks.
        public let rule: Rule
        /// The connection the event reports, or `nil` for a gap, a marker or a look.
        public let connection: ConnectionID?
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
        /// Outside a run, an `updated` of a connection that was not sighted and still is not, with another `lastSeen`:
        /// while not sighted, its last real sighting does not move.
        case lastSeenMovedWhileNotSighted
    }

    /// Which way a `lookedAt` breaks the contract. Its moment going back is `timeWentBack`, and one after the moment a
    /// resync describes is `brokenResync(.momentAfterResync)`.
    enum LookedCause: String, Sendable, Hashable, CaseIterable {
        /// A `lookedAt` from a provider with exact times, which has no looks.
        case withoutLooks
        /// After a `lookedAt`, an event that reports its moment: an event of that look after the event that ended it.
        case eventOfItsLookAfterIt
        /// In a run, an event after its restated `lookedAt` other than the marker: the latest look is the run's last
        /// event before its marker.
        case notLastInRun
    }
}

extension ConnectionEvent {
    /// Whether this event ends a run (its marker) or voids it (a new fall behind): the only events after a run's
    /// restated latest look.
    var endsOrVoidsRun: Bool {
        switch self {
        case .resynchronized: true
        case let .gap(gap): gap.reason.startsResync
        case .appeared, .updated, .ended, .lookedAt: false
        }
    }

    /// The connection this event reports, or `nil` for a gap, a marker or a look.
    var connectionID: ConnectionID? {
        switch self {
        case let .appeared(connection), let .updated(connection), let .ended(connection): connection.id
        case .gap, .resynchronized, .lookedAt: nil
        }
    }
}
