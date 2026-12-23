// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What a later answer about a process says of the connections that were handed over before it.
struct FlowCorrection: Sendable {
    /// The process.
    let process: ProcessKey

    /// Whether no other answer is waited for.
    let isFinal: Bool

    /// Whether where its connections go may be stored.
    let keepsFarEnds: Bool

    /// Whether those of its first records that wait with a final answer lose where they go too. Never with
    /// `keepsFarEnds`.
    let clearsSettled: Bool

    /// The connections handed over on a provisional answer that are still remembered. Any other of the process was
    /// handed over on a final answer, and stays whose it is.
    let awaited: Set<ConnectionID>

    /// Who they are in a first record, by how each was joined.
    let openings: [JoinFlags: FlowAttribution]

    /// Who they are in a revision, by how each was joined.
    let revisions: [JoinFlags: FlowAttribution]

    /// Whether a first record that waits may no longer say where its connection goes.
    func takesBack(_ item: FlowItem) -> Bool {
        guard !keepsFarEnds, item.opensWithFarEnd, let opening = item.opening else { return false }
        return awaited.contains(opening.facts.connection) || (clearsSettled && item.processToClear == process)
    }

    /// Who a first record is attributed to from now on, or `nil` when it stays whose it is.
    func answer(for opening: FlowOpening) -> FlowAttribution? {
        awaited.contains(opening.facts.connection) ? openings[opening.attribution.joinFlags] : nil
    }
}

/// What became of the first records that waited.
struct FlowCorrected: Sendable {
    /// How many first records of each connection are attributed by the new answer. An identifier is never used again
    /// (architecture §16.2), so it is one. It is counted all the same: were one used twice, the other row would still
    /// have its revision.
    var attributed: [ConnectionID: Int] = [:]

    /// How many no longer say where their connection goes.
    var takenBack = 0

    /// Those of them that stay whose they are, their answer having been final.
    var settled: [ConnectionID] = []

    /// Notes what was done with the first record of a connection.
    mutating func note(_ connection: ConnectionID, isAttributed: Bool, isTakenBack: Bool) {
        if isAttributed {
            attributed[connection, default: 0] += 1
        }
        if isTakenBack {
            takenBack += 1
        }
        if isTakenBack, !isAttributed {
            settled.append(connection)
        }
    }

    /// Whether a first record of a connection, not asked for yet, is one of them.
    mutating func take(_ connection: ConnectionID) -> Bool {
        guard let left = attributed[connection], left > 0 else { return false }
        attributed[connection] = left - 1
        return true
    }
}
