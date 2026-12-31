// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What the store holds with no end: at a start, what the last run of Sight left when it stopped. The pipeline ends it
/// before it writes anything new.
public struct FlowLeftovers: Sendable, Hashable {
    /// An open connection and the run it is of. Nothing of where it goes is read.
    public struct Connection: Sendable, Hashable {
        /// The connection.
        public let id: ConnectionID

        /// Its run.
        public let run: FlowRunID

        /// Makes one.
        public init(id: ConnectionID, run: FlowRunID) {
            self.id = id
            self.run = run
        }
    }

    /// Nothing was left.
    public static let none = FlowLeftovers(runs: [], connections: [], sessions: [])

    /// The runs with no end, the earliest first.
    public let runs: [FlowRunRecord]

    /// The connections with no end.
    public let connections: [Connection]

    /// The sessions with no end.
    public let sessions: [FlowSession]

    /// Losses already recorded past the progress of an unfinished run.
    public let losses: [FlowGapRecord]

    /// Makes what was left.
    public init(
        runs: [FlowRunRecord], connections: [Connection], sessions: [FlowSession], losses: [FlowGapRecord] = []
    ) {
        self.runs = runs
        self.connections = connections
        self.sessions = sessions
        self.losses = losses
    }
}

extension FlowLeftovers: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<leftovers>"
}
