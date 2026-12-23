// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// A connection as its latest record has it, with what its earlier records said that the latest need not repeat.
struct FollowedConnection {
    /// The latest record.
    private(set) var record: ConnectionActivity

    /// Whether the actor had not been seen to contact the destination before. As the timeline has it, this is what the
    /// record that first named the actor and the destination said: a later record need not repeat it (`BurstShare`).
    private(set) var isNew: Observed<Bool>

    /// The latest moment it opened, closed or carried more, which is what counts as activity of the session it belongs
    /// to (actors-and-agents §4). A later sighting of a connection that carries nothing more is not activity.
    private(set) var latestActivity: Date

    /// Where the latest record is among the day's records.
    private(set) var order: Int

    /// The last counts known of it, or `nil` when none were.
    private var carried: ByteCounts?

    /// Follows a connection from its first record.
    init(_ record: ConnectionActivity, order: Int) {
        self.record = record
        self.order = order
        carried = if case let .known(bytes) = record.bytes {
            bytes
        } else {
            nil
        }
        isNew = record.firstContact.forActor
        latestActivity = record.firstSeen
        // What a first record says it has carried moved at some moment before the record. It is taken as at the last
        // sighting, so that a session whose connection was busy unseen is never called idle.
        if record.end == nil, record.bytes.carriesMore(than: nil) {
            latestActivity = max(latestActivity, record.lastSeen)
        }
        note(end: record.end)
    }

    /// Takes in a later record of the same connection.
    mutating func follow(_ next: ConnectionActivity, order: Int) {
        let before = BurstKey(record)
        let after = BurstKey(next)
        if before.subject != after.subject || before.destination != after.destination {
            isNew = next.firstContact.forActor
        }
        if next.bytes.carriesMore(than: carried) {
            latestActivity = max(latestActivity, next.lastSeen)
        }
        if case let .known(bytes) = next.bytes {
            carried = bytes
        }
        note(end: next.end)
        record = next
        self.order = order
    }

    private mutating func note(end: ConnectionEnd?) {
        if let end, end.time > latestActivity {
            latestActivity = end.time
        }
    }

    /// Whether something may move on it unseen: it has not been said to end, and its latest record does not know
    /// exactly what it has carried. Such a connection is no evidence of quiet (the lead's ruling on the feed's review):
    /// an agent may be streaming an answer over it. One whose count is known tells of every change, so an unchanged
    /// count is quiet.
    var movesUncounted: Bool {
        record.end == nil && !(record.bytes.isKnown && record.coverage.bytes == .exact)
    }

    /// Whether the connection is open now, by the reading the timeline's "is talking to" has (`Burst.isTalking(at:)`):
    /// seen since the latest gap in the connection stream, and within its provider's interval and the allowance of how
    /// far that stream was read. One from a provider that tells of every change is open until it says otherwise.
    func isOpenNow(at watermark: Watermark, latestGap: ObservationGap?, allowance: Duration) -> Bool {
        guard record.end == nil else { return false }
        if let latestGap, record.lastSeen <= latestGap.from {
            return false
        }
        guard let interval = record.interval else { return true }
        guard case let .known(through) = watermark.connections else { return false }
        return through <= record.lastSeen.adding(interval).adding(allowance)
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
