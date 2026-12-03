// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore

/// One sample process from start to exit, and what a provider reports about it along the way.
struct ProcessLife: Sendable, Equatable {
    /// The process as it stands once everything about it has been reported.
    let final: ObservedProcess

    /// Whether the process is running at `time`.
    func isRunning(at time: Date) -> Bool {
        final.firstSeen <= time && (final.exit.map { $0.time > time } ?? true)
    }

    /// The process as a provider describes it at `time`, while it is running.
    func record(at time: Date) -> ObservedProcess {
        var record = final
        record.exit = nil
        record.lastSeen = time
        return record
    }

    /// Everything a provider reports about it, in order.
    var changes: [Timed<ProcessEvent>] {
        var changes = [Timed(time: final.firstSeen, event: ProcessEvent.appeared(record(at: final.firstSeen)))]
        if let exit = final.exit {
            changes.append(Timed(time: exit.time, event: .exited(final.key, exit)))
        }
        return changes
    }
}
