// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet

/// The generated days as other sources would have told of them.
extension SessionPagePropertyTests {
    /// Who told of a day's connections, and what the day's sources can know now.
    enum Kind: CaseIterable {
        /// A source that can know everything told of each, and is there still.
        case told
        /// The sampling provider looked, and there was no other: every day of the first release.
        case looked
        /// About half were told of, by a source that is gone, and the others were looked at.
        case halfTold
        /// Each was looked at, and a source that can know everything is there by now.
        case lookedSoFar

        var sources: AgentSessionReading.Connections {
            let sampling = ProviderCapabilities.sampling
            return switch self {
            case .told, .lookedSoFar: .seen(Record.coverage(), areDecided: true)
            case .looked, .halfTold: .seen(sampling.coverage, areDecided: sampling.canEnforce)
            }
        }

        /// A generated day's input as this day has it.
        func input(_ input: BurstGrouper.Input) throws -> BurstGrouper.Input {
            guard case let .connection(record) = input else { return input }
            let isLookedAt = switch self {
            case .told: false
            case .looked, .lookedSoFar: true
            case .halfTold: record.id.rawValue.uuid.15.isMultiple(of: 2)
            }
            return isLookedAt ? try .connection(record.looked()) : input
        }
    }
}

private extension ConnectionActivity {
    /// The same connection as looks find it: with no name, no count, no decision and no first contact, and an address
    /// for whatever is not on this Mac. One not kept stays so.
    func looked() throws -> ConnectionActivity {
        let sampling = ProviderCapabilities.sampling
        let address: InternetAddress = if case let .known(endpoint) = remote {
            endpoint.address
        } else {
            .ipv4(203, 0, 113, 200)
        }
        let seen = switch destination.naming {
        case .thisMac, .notKept: destination
        case let .address(address, _): try Places.address(address, .notCovered)
        case .service, .host: try Places.address(address, .notCovered)
        }
        return try ConnectionActivity(
            id: id, subject: subject, tool: tool, destination: seen, remote: remote, direction: direction,
            bytes: .unknown(.notCovered), firstSeen: firstSeen, firstSeenIsStart: false, lastSeen: lastSeen,
            end: end.map { ConnectionEnd(time: $0.time, isExact: false) }, firstContact: .notKnown, verdict: nil,
            reason: nil, hold: nil, coverage: sampling.coverage, interval: sampling.interval
        )
    }
}
