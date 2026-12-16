// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

public extension SamplingState {
    /// The opening of a new process stream, which like a resync restates what is known and ends with the
    /// `resynchronized` marker: `appeared` for every running process the stream has reported (one waiting over the
    /// limit is not open), as it stands after the latest completed look. Before the first look it is the marker alone,
    /// and that look's events follow it.
    ///
    /// Each record keeps the `firstSeen` it was first given and its own last sighting: the latest look's moment for a
    /// process that look read, an older one for a process it could not read (its key could not be read, or a list cut
    /// at its cap left it out). A process comes after every ancestor of it the opening also lists, whatever their
    /// moments: ancestor order, not time order.
    func processOpening() -> [ProcessEvent] {
        let byAncestry = AncestorOrder.ordered(runningProcesses.map { .appeared($0) }) { [table, running] key in
            (running[key] ?? table.process(key))?.parent.knownKey
        }
        return byAncestry + [.resynchronized]
    }

    /// The opening of a new connection stream, ended by the `resynchronized` marker: `appeared` for every open
    /// connection the stream has reported (one waiting over the limit is not open), as it stands after the latest
    /// completed look, in the order they were reported. Before the first look it is the marker alone.
    ///
    /// Each carries its own last sighting: the latest look's moment, or an older one for a connection the latest look
    /// did not read.
    func connectionOpening() -> [ConnectionEvent] {
        open.values.sorted { $0.sequence < $1.sequence }.map { .appeared($0.record) } + [.resynchronized]
    }

    /// What the connection provider can tell now: its table, with the interval in force, the counts of the latest look,
    /// which are not known before the first, and the latest look that did not stop at a cap.
    ///
    /// The pass and the delivery of a look's events to every subscriber happen in one call
    /// (`SamplingCore.completeLook`) on the provider's actor, so these capabilities never report a look's moment before
    /// its events are in every subscriber's buffer.
    func connectionCapabilities(interval: Duration) -> ProviderCapabilities {
        var capabilities = configuration.connectionCapabilities
        capabilities.interval = interval
        capabilities.latestLook = latestUncappedLook.map { .known($0) } ?? .unknown(.notReported)
        if let latestCounts {
            capabilities.unreadableProcesses = .known(latestCounts.unreadableProcesses)
            capabilities.connectionsOverLimit = .known(latestCounts.connectionsOverLimit)
        } else {
            capabilities.unreadableProcesses = .unknown(.notReported)
            capabilities.connectionsOverLimit = .unknown(.notReported)
        }
        return capabilities
    }

    /// What the process provider can tell now: its table, with the interval in force and the count over the limit
    /// at the latest look, which is not known before the first.
    func processCapabilities(interval: Duration) -> ProcessCapabilities {
        var capabilities = configuration.processCapabilities
        capabilities.interval = interval
        capabilities.processesOverLimit = latestCounts.map { .known($0.processesOverLimit) } ?? .unknown(.notReported)
        return capabilities
    }
}
