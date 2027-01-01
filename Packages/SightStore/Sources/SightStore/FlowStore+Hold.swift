// SPDX-License-Identifier: Apache-2.0

import SightFlows

public extension FlowStore {
    /// The latest change still holding the writer, shared by all handles on the database.
    nonisolated var hold: FlowHold? {
        database.farEnds.withLock(\.hold)
    }

    /// Whether the open database allows reads that say where a connection went.
    nonisolated var givesFarEnds: Bool {
        !database.isClosed && clearing == nil
    }

    /// Nil when open, zero at the beginning of a hold, ten or more for a long hold.
    nonisolated var holdAttempts: Int? {
        database.farEnds.withLock { $0.hold == nil ? nil : $0.attempts }
    }

    /// Close synchronously at discovery, before looking up the new list. Only this latest change can reopen.
    nonisolated func holdWriting() -> FlowHold {
        let (change, began) = database.farEnds.withLock { gate in
            let began = gate.hold == nil
            return (gate.holdWriting(), began)
        }
        if began {
            logHold(0)
        }
        return change
    }

    /// The owner counts unsuccessful attempts at the whole change, including discovery and saving the list.
    nonisolated func failedAttempt(_ change: FlowHold) {
        if database.farEnds.withLock({ $0.failedAttempt(change) }) {
            logHold(10)
        }
    }

    /// Ends the hold only if the pipeline cleared its queue by the list still in force.
    nonisolated func resume(_ clearance: FlowClearance) -> Bool {
        database.farEnds.withLock { $0.resume(clearance) }
    }

    /// A stop loses the connections that wait. It must not lose how the next list can find those already stored.
    func writeSignaturesAtStop(_ signatures: [FlowSignature]) async throws(FlowSinkError) {
        try await transaction("complete stored programs", recording: true) { [self] connection in
            guard database.farEnds.withLock({ $0.hold != nil && $0.hasCleared }) else { return }
            var writer = try FlowWriter(connection, memory: FlowMemory(), classifier: classifier)
            let find = try connection.cachedStatement(sql: StoreSQL.processFind)
            for signature in signatures {
                let process = signature.process
                if let id = try writer.row(find, process.key.columns) {
                    try writer.teachProgram(of: process, id: id, signingOnly: true)
                }
            }
        }
    }

    /// Nothing of a batch passes here. A stop covers only the part not already saved by the reader.
    func writeLosses(_ gaps: [FlowGap]) async throws(FlowSinkError) {
        guard !gaps.isEmpty else { return }
        try await transaction("record lost connections", recording: true) { [database] connection in
            guard database.farEnds.withLock({ $0.hold != nil && $0.hasCleared }) else { return }
            let life = database.time.life
            for loss in gaps {
                let gap = try FlowGap(
                    source: loss.source, stream: loss.stream, gap: life?.stored(loss.gap) ?? loss.gap
                )
                switch gap.gap.reason {
                case .subscriberFellBehind:
                    try FlowWriter.store(gap, in: connection)
                case .fellBehind:
                    let saved = try FlowReader(connection).losses(since: gap.gap.from)
                    for part in gap.subtracting(saved) {
                        try FlowWriter.store(part, in: connection)
                    }
                default:
                    throw FlowRefusal.notRecorderLoss
                }
            }
        }
    }
}
