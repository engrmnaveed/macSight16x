// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

public extension SamplingState {
    /// The moment a resync made now describes: the latest completed look or round of the fork watch, or `start` before
    /// the first.
    func resyncMoment(orStart start: Date) -> Date {
        latestMoment ?? start
    }

    /// Every connection open now, as it stands, as the `appeared` events a resync restates, in the order reported.
    func connectionsOpenNow() -> [ConnectionEvent] {
        openConnections.map { .appeared($0) }
    }

    /// Every running process the stream reported, as it stands, as the `appeared` events a resync restates.
    func processesRunningNow() -> [ProcessEvent] {
        runningProcesses.map { .appeared($0) }
    }

    /// A process resync's events in the order the contract asks for: ancestor order, exits and reports together, a
    /// parent's exit before its child's report, whatever their moments. A process's parent is the one its own record
    /// names, or else the one the provider keeps. The table keeps the final record of every exit a subscriber has still
    /// to be given, and so the chain of parents above it (`look(at:causes:found:keeping:keepingExits:)`): a process
    /// between two the resync reports is found even after its own exit's minute, unless the table's limit on exits
    /// let it go first (`ProcessTableState.exitsDroppedAtLimit`).
    func processResyncOrder(_ events: [ProcessEvent]) -> [ProcessEvent] {
        var named: [ProcessKey: ProcessKey] = [:]
        for event in events {
            switch event {
            case let .appeared(process), let .changed(process), let .exited(process):
                if let parent = process.parent.knownKey {
                    named[process.key] = parent
                }
            case .gap, .resynchronized, .firstPassEnded:
                break
            }
        }
        return AncestorOrder.ordered(events) { [table, running] key in
            named[key] ?? (running[key] ?? table.process(key))?.parent.knownKey
        }
    }
}
