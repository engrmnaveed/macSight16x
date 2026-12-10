// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

public extension SamplingState {
    /// The opening of a new process stream: `appeared` for every running process the stream has reported, as it
    /// stands after the latest completed look. Empty before the first: a subscription begins at a look.
    ///
    /// Each record keeps the `firstSeen` it was first given and carries its last sighting, which is the latest look's
    /// moment for every process that look read. One it could not read (its pid was listed but its key could not be
    /// read, or a list cut at its cap left it out) keeps an earlier sighting and so comes first, even before an
    /// ancestor of it that carries the later moment: the contract has no rule for that yet (architecture §16.8).
    /// Among records that share a moment, ancestors come first.
    func processOpening() -> [ProcessEvent] {
        guard lastCompletedLook != nil else { return [] }
        let byAncestry = AncestorOrder.ordered(runningProcesses.map { .appeared($0) }) { [table, running] key in
            (running[key] ?? table.process(key))?.parent.knownKey
        }
        return byAncestry.enumerated().sorted { lhs, rhs in
            let (left, right) = (lhs.element.moment, rhs.element.moment)
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The opening of a new connection stream: `appeared` for every open connection the stream has reported, as it
    /// stands after the latest completed look, in the order they were reported. Empty before the first look.
    ///
    /// Each carries its last sighting: the latest look's moment, or an earlier one for a connection of a process that
    /// look could not read, which so comes first.
    func connectionOpening() -> [ConnectionEvent] {
        guard lastCompletedLook != nil else { return [] }
        return open.values.sorted { lhs, rhs in
            lhs.record.lastSeen != rhs.record.lastSeen
                ? lhs.record.lastSeen < rhs.record.lastSeen
                : lhs.sequence < rhs.sequence
        }.map { .appeared($0.record) }
    }

    /// What the connection provider can tell now: its table, with the interval in force and the counts of the latest
    /// look, which are not known before the first.
    func connectionCapabilities(interval: Duration) -> ProviderCapabilities {
        var capabilities = configuration.connectionCapabilities
        capabilities.interval = interval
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

private extension ProcessEvent {
    /// The moment the event reports.
    var moment: Date {
        switch self {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .gap(gap): gap.from
        case .resynchronized: .distantPast
        }
    }
}
