// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// A connection as its latest record has it, with what its earlier records said that the latest need not repeat.
struct FollowedConnection: Equatable {
    /// The latest record.
    private(set) var record: ConnectionActivity

    /// Whether the actor contacted the destination today for the first time. As the timeline has it, this is what the
    /// record that first named the actor and the destination said: a later record need not repeat it (`BurstShare`).
    /// One first seen before the day was no first contact of today's, whatever its records say, which is the day's
    /// ledger's rule too (`LedgerFirstContact`).
    private(set) var isNew: Observed<Bool>

    /// Whether it was first seen before the day began.
    private let wasOpenBefore: Bool

    /// The latest moment it opened, closed or carried more, which is what counts as activity of the session it belongs
    /// to (actors-and-agents §4). A later sighting of a connection that carries nothing more is not activity. Where
    /// when is not known it is the latest it can have been, so that no quiet is counted from too early.
    private(set) var latestActivity: Date

    /// The latest of those moments that was seen, or `nil` when none was (the lead's ruling on the feed's check). Three
    /// were not:
    ///
    /// - One inside a gap in the connection stream, the gap's end included: the look that ends a gap finds what is open
    ///   and what has changed, and not when.
    /// - The first sighting of a connection that a source told of every start found already open.
    /// - A first count, unless the source saw the connection start and counts all it carries: it may have carried that
    ///   long before.
    private(set) var latestSeen: Date?

    /// Where its first record is among the day's records, and where its latest is.
    let first: BurstGrouper.Arrival
    private(set) var latest: BurstGrouper.Arrival

    /// What it carried in the day, by the rule the day's ledger counts by.
    private(set) var count: LedgerCount

    /// The last counts known of it, or `nil` when none were.
    private var carried: ByteCounts?

    /// The latest moment any record knew it to be open.
    private var lastKnownOpen: Date

    /// Follows a connection from its first record, in the day that began at `dayStart`. `gaps` are the connection
    /// stream's, in which nothing was seen.
    init(_ record: ConnectionActivity, at arrival: BurstGrouper.Arrival, dayStart: Date, gaps: [StreamGap]) {
        self.record = record
        first = arrival
        latest = arrival
        count = LedgerCount(record, start: dayStart)
        carried = nil
        lastKnownOpen = record.lastKnownOpen
        wasOpenBefore = record.firstSeen < dayStart
        isNew = wasOpenBefore ? .known(false) : record.firstContact.forActor
        latestActivity = record.firstSeen
        // A source that looks at intervals never sees a start: the look that first finds a connection stands for it.
        note(record.firstSeen, isSeen: record.firstSeenIsStart || record.interval != nil, but: gaps)
        // What a first record says it has carried moved at some moment before the record. It is taken as at the last
        // sighting, so that a session whose connection was busy unseen is never called idle.
        if record.end == nil {
            noteCarried(by: record, but: gaps)
        }
        if case let .known(bytes) = record.bytes {
            carried = bytes
        }
        note(end: record.end, but: gaps)
    }

    /// Takes in a later record of the same connection, with every gap of the connection stream up to it.
    mutating func follow(_ next: ConnectionActivity, at arrival: BurstGrouper.Arrival, gaps: [StreamGap]) {
        let before = BurstKey(record)
        let after = BurstKey(next)
        if !wasOpenBefore, before.subject != after.subject || before.destination != after.destination {
            isNew = next.firstContact.forActor
        }
        noteCarried(by: next, but: gaps)
        if case let .known(bytes) = next.bytes {
            carried = bytes
        }
        note(end: next.end, but: gaps)
        count.note(next)
        lastKnownOpen = max(lastKnownOpen, next.lastKnownOpen)
        record = next
        latest = arrival
    }

    /// Lets go of where it went, and of whether that place was new: what it would be had no record said where.
    mutating func forgetPlace() {
        record = record.placeNotKept
        if !wasOpenBefore {
            isNew = record.firstContact.forActor
        }
    }

    /// Notes that it had carried more by a record's last sighting than the last count known of it.
    private mutating func noteCarried(by next: ConnectionActivity, but gaps: [StreamGap]) {
        guard next.bytes.carriesMore(than: carried) else { return }
        let isSeen = carried != nil || (next.firstSeenIsStart && next.coverage.bytes == .exact)
        note(next.lastSeen, isSeen: isSeen, but: gaps)
    }

    private mutating func note(end: ConnectionEnd?, but gaps: [StreamGap]) {
        if let end {
            note(end.time, isSeen: true, but: gaps)
        }
    }

    /// Notes a moment it was active, which was seen unless it lies in a gap. One that is not a number is not taken.
    private mutating func note(_ moment: Date, isSeen: Bool, but gaps: [StreamGap]) {
        if moment > latestActivity {
            latestActivity = moment
        }
        guard isSeen, !gaps.contains(where: { $0.from < moment && moment <= $0.to }) else { return }
        if moment > latestSeen ?? .distantPast {
            latestSeen = moment
        }
    }

    /// Whether it is in the day that began at `start`, by the rule the day's ledger has: still open, or last known to
    /// be open since (`ConnectionActivity.lastKnownOpen`).
    func isInDay(from start: Date) -> Bool {
        record.end == nil || lastKnownOpen >= start
    }

    /// Whether something may move on it unseen: it has not been said to end, and its latest record does not know
    /// exactly what it has carried. Such a connection is no evidence of quiet (the lead's ruling on the feed's review):
    /// an agent may be streaming an answer over it. One whose count is known tells of every change, so an unchanged
    /// count is quiet.
    var movesUncounted: Bool {
        record.end == nil && !(record.bytes.isKnown && record.coverage.bytes == .exact)
    }

    /// Whether what it carries goes through, by its latest record. Not while it is held, or once it was stopped, though
    /// its program may keep it open: then nothing is said to be talking over it. One nothing decided on goes through,
    /// and so does every one of another account's, for which nothing is decided
    /// (`ConnectionActivity.isDecidedForPerson`).
    var isLetThrough: Bool {
        guard record.isDecidedForPerson else { return true }
        guard record.verdict != .stop else { return false }
        return switch record.hold?.outcome {
        case .allowedOnce, .allowedForSession, .addedToScope: true
        case .waiting, .keptStoppedByYou, .stoppedAtTimeout: false
        case nil: record.verdict != .hold
        }
    }

    /// Whether it was active later than another connection, or its latest record was read later where both were active
    /// at one moment: an order in which no two are the same.
    func wasActive(after other: FollowedConnection) -> Bool {
        latestActivity == other.latestActivity
            ? other.latest.comesBefore(latest)
            : latestActivity > other.latestActivity
    }

    /// Whether the connection is open now, by the rule the day's ledger has too (`OpenNow`).
    func isOpenNow(at watermark: Watermark, latestGap: StreamGap?, allowance: Duration) -> Bool {
        let now = OpenNow(
            readThrough: watermark.connections, latestGapStart: latestGap?.from, allowance: allowance
        )
        return record.end == nil && now.holds(lastSeen: record.lastSeen, interval: record.interval)
    }
}

private extension Observed<ByteCounts> {
    /// Whether these counts are known and other than the last ones known, or than none carried when none were.
    func carriesMore(than last: ByteCounts?) -> Bool {
        if case let .known(counts) = self {
            counts != (last ?? ByteCounts(sent: 0, received: 0))
        } else {
            false
        }
    }
}
