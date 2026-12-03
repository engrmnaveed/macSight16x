// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

/// One sample connection from start to end, and what a provider reports about it along the way.
///
/// It appears with nothing carried yet, its byte counts are reported once (when it ends, or a few seconds in
/// for one still open at "now"), and it ends at an exact moment.
struct ConnectionLife: Sendable, Equatable {
    /// The connection as it stands once everything about it has been reported.
    let final: ObservedConnection

    /// When its byte counts are reported. Never after the scenario's "now".
    let reported: Date

    /// Whether the connection is open at `time`.
    func isOpen(at time: Date) -> Bool {
        final.firstSeen <= time && (final.end.map { $0.time > time } ?? true)
    }

    /// The connection as a provider describes it at `time`, while it is open.
    func record(at time: Date) -> ObservedConnection {
        var record = final
        record.end = nil
        record.lastSeen = time
        if time < reported {
            record.bytes = .known(ByteCounts(sent: 0, received: 0))
        }
        return record
    }

    /// Everything a provider reports about it, in order.
    var changes: [Timed<ConnectionEvent>] {
        var changes = [
            Timed(time: final.firstSeen, event: ConnectionEvent.appeared(record(at: final.firstSeen))),
            Timed(time: reported, event: .updated(record(at: reported))),
        ]
        if let end = final.end {
            changes.append(Timed(time: end.time, event: .ended(final.id, end)))
        }
        return changes
    }
}
