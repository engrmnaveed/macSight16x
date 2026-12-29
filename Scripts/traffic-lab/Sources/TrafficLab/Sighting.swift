// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightFlows
import SightNet

/// One connection as the pipeline would have stored it, reduced to what the lab compares.
struct Sighting: Sendable, Hashable {
    /// Which end of which connection it is.
    enum End: Sendable, Hashable {
        /// The end of a client of the lab's: whose port of the server it goes to, and the port it comes from.
        case client(LabOwner, port: UInt16)
        /// The server's own end, in the lab's process.
        case server(LabOwner, port: UInt16)
        /// Where it goes was not kept.
        case notKept
        /// Neither end is the lab's server.
        case other
    }

    let end: End

    /// The process it was reported for.
    let process: ProcessKey?

    /// The session it was stored under, or `nil` for none.
    let session: SessionRoot?

    let firstSeen: Duration
    let lastSeen: Duration

    /// Whether the record says that it ended.
    let isOver: Bool

    /// Whether the answer to who made it could still have changed.
    let isProvisional: Bool
}

extension Sighting {
    /// Reduces a stored connection. `owners` are the ports of the lab's server.
    init(
        _ facts: FlowFacts,
        _ attribution: FlowAttribution,
        isOver: Bool,
        owners: [UInt16: LabOwner],
        clock: LabClock
    ) {
        let loopback = InternetAddress.ipv4(127, 0, 0, 1)
        if facts.isFarEndNotKept {
            end = .notKept
        } else if case let .known(remote) = facts.remote, case let .known(local) = facts.local,
                  remote.address == loopback, local.address == loopback
        {
            if let owner = owners[remote.port] {
                end = .client(owner, port: local.port)
            } else if let owner = owners[local.port] {
                end = .server(owner, port: remote.port)
            } else {
                end = .other
            }
        } else {
            end = .other
        }
        process = facts.process.value
        session = attribution.session
        firstSeen = clock.time(of: facts.firstSeen)
        lastSeen = clock.time(of: facts.end?.time ?? facts.lastSeen)
        self.isOver = isOver
        isProvisional = attribution.joinFlags.contains(.provisional)
    }
}
