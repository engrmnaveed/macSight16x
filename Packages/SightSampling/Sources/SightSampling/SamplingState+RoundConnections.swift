// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

extension SamplingState {
    /// Compares the sockets a round of the fork watch read with the connections the stream has reported, by a look's
    /// rules, for the processes the round can say something about: those of the person's it read whole, and those it
    /// found gone. Every other process is not read, so its connections stay as they are.
    ///
    /// A round in which every process read whole holds the same connected sockets as when a round last compared it,
    /// with no look since, and none was found gone, compares nothing: most reads of a polled child find nothing new.
    /// Returns the round's connection events: the ends and the connections sighted again first, then the connections
    /// reported for the first time.
    mutating func compareRoundConnections(
        _ processes: ProcessCensus,
        sockets: [ProcessKey: SocketsReading],
        gone: Set<ProcessKey>,
        at moment: Date
    ) -> [ConnectionEvent] {
        guard let comparison = roundComparison(processes, sockets: sockets, gone: gone) else { return [] }
        let census = SocketCensus(
            processes,
            sockets: comparison.compared,
            person: configuration.personUserID,
            readAfterExit: readAfterExit,
            holders: []
        )
        let room = max(0, configuration.openRecordLimit - open.count)
        var events: [ConnectionEvent] = []
        var touched = carryRelevant(comparison, census: census, at: moment, changes: &events)
        touched.formUnion(admitInRound(comparison.scope, census: census, room: room, at: moment, into: &events))
        // Who may hold each socket the round touched: whoever it saw holding it, and whoever was known to hold it and
        // was not read. A socket no connection stands for any more has no entry, as after a look.
        let standing = Set(open.keys.map(\.socket))
        for socket in touched {
            guard standing.contains(socket) else {
                socketHolders[socket] = nil
                continue
            }
            let unread = (socketHolders[socket] ?? []).filter { census.isUnread($0) }
            socketHolders[socket] = unread.union(census.holders(of: socket))
        }
        return events
    }

    /// What a round compares: the sockets of the processes it read whole or found gone, the processes it can say
    /// something about, and the sockets they were seen holding; `nil` when nothing changed since the round before.
    private struct RoundComparison {
        var compared: [ProcessKey: SocketsReading] = [:]
        var scope: Set<ProcessKey>
        var seen: Set<SocketIdentity> = []
    }

    /// What the round compares, or `nil` when every process it read whole holds what it held when a round last
    /// compared it, and none is gone. Notes what each holds for the next round.
    private mutating func roundComparison(
        _ processes: ProcessCensus,
        sockets: [ProcessKey: SocketsReading],
        gone: Set<ProcessKey>
    ) -> RoundComparison? {
        var comparison = RoundComparison(scope: gone)
        var held: [ProcessKey: Set<SocketIdentity>] = [:]
        for facts in processes.identified where facts.ownerUserID == .known(configuration.personUserID) {
            switch sockets[facts.key] {
            case let .complete(list)?:
                comparison.compared[facts.key] = .complete(list)
                held[facts.key] = Set(list.compactMap(SocketIdentity.init))
            case .failed(.gone)?:
                comparison.compared[facts.key] = .failed(.gone)
                comparison.scope.insert(facts.key)
            case .stoppedAtCap?, .failed?, .notRead?, nil:
                break
            }
        }
        guard !comparison.scope.isEmpty || held.contains(where: { roundSockets[$0.key] != $0.value }) else {
            return nil
        }
        for (key, sockets) in held {
            comparison.scope.insert(key)
            comparison.seen.formUnion(sockets)
            roundSockets[key] = sockets
        }
        for key in comparison.scope where held[key] == nil {
            roundSockets[key] = nil
        }
        return comparison
    }

    /// Carries the connections the round can say something about, by a look's rules: those of a process in its scope,
    /// and those whose socket a process in its scope holds, or was known to hold. The ends, and the connections the
    /// round saw again after a look could not, go to `changes`. Returns the sockets it touched.
    private mutating func carryRelevant(
        _ comparison: RoundComparison,
        census: SocketCensus,
        at moment: Date,
        changes: inout [ConnectionEvent]
    ) -> Set<SocketIdentity> {
        let relevant = open.filter { key, _ in
            comparison.scope.contains(key.process) || comparison.seen.contains(key.socket)
                || !(socketHolders[key.socket]?.isDisjoint(with: comparison.scope) ?? true)
        }.sorted { $0.value.sequence < $1.value.sequence }
        for (key, connection) in relevant {
            open[key] = nil
            if let carried = carriedInRound(key, connection, census: census, at: moment) {
                open[carried.key] = carried.connection
                if carried.connection.record.sighted != connection.record.sighted {
                    changes.append(.updated(honest(carried.connection.record)))
                }
            } else {
                var final = connection.record
                final.end = ConnectionEnd(time: moment, isExact: false)
                changes.append(.ended(honest(final)))
            }
        }
        return Set(relevant.map(\.key.socket))
    }

    /// Admits, while the stream has room, the connections of the round's scope that wait and are still held, and those
    /// it saw for the first time; the rest wait. The reports go to `events`. Returns the sockets of those admitted.
    private mutating func admitInRound(
        _ scope: Set<ProcessKey>,
        census: SocketCensus,
        room: Int,
        at moment: Date,
        into events: inout [ConnectionEvent]
    ) -> Set<SocketIdentity> {
        var candidates: [ConnectionKey: WaitingConnection] = [:]
        for (key, waiting) in waitingConnections where scope.contains(key.process) {
            waitingConnections[key] = nil
            switch census.status(of: key.process) {
            case let .read(sockets) where sockets.contains(key.socket):
                var still = waiting
                still.lastSeen = moment
                candidates[key] = still
            case .unread:
                waitingConnections[key] = waiting
            case .read, .gone:
                break
            }
        }
        let taken = Set(open.keys.map(\.socket)).union(waitingConnections.keys.map(\.socket))
            .union(candidates.keys.map(\.socket))
        for sighting in newSightings(in: census, taken: taken, at: moment) {
            candidates[ConnectionKey(process: sighting.process, socket: sighting.socket)] = sighting
        }
        var reported: Set<SocketIdentity> = []
        for (index, candidate) in candidates.values.sorted(by: Self.admissionOrder).enumerated() {
            let key = ConnectionKey(process: candidate.process, socket: candidate.socket)
            guard index < room else {
                waitingConnections[key] = candidate
                continue
            }
            let sequence = ids.issued
            let record = honest(admitted(candidate, at: moment))
            open[key] = OpenConnection(record: record, sequence: sequence)
            events.append(.appeared(record))
            reported.insert(key.socket)
        }
        return reported
    }

    /// Where a reported connection stands after a round, by a look's rules: still held and kept, not read and kept as
    /// it was, handed on to another holder, or `nil` when it ended. A round that saw its socket leaves it sighted and
    /// last seen then. One that could not tell leaves its sighting as it was: a round reads a few processes, so a
    /// holder it did not read is not one a look could not read.
    private func carriedInRound(
        _ key: ConnectionKey,
        _ connection: OpenConnection,
        census: SocketCensus,
        at moment: Date
    ) -> (key: ConnectionKey, connection: OpenConnection)? {
        switch census.status(of: key.process) {
        case let .read(sockets) where sockets.contains(key.socket):
            return (key, connection.seen(at: moment))
        case .unread:
            return (key, census.holder(of: key.socket) == nil ? connection : connection.seen(at: moment))
        case .read, .gone:
            if let holder = census.holder(of: key.socket) {
                return (ConnectionKey(process: holder, socket: key.socket), connection.seen(at: moment))
            }
            let unread = (socketHolders[key.socket] ?? []).filter { census.isUnread($0) }
            if let holder = unread.min(by: Self.started) {
                return (ConnectionKey(process: holder, socket: key.socket), connection)
            }
            return nil
        }
    }
}
