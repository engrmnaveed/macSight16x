// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling

extension PlainSampler {
    /// What a plain look read of the person's processes' sockets.
    struct Read {
        var whole: [ProcessKey: [SocketReading]] = [:]
        var goneAtRead: Set<ProcessKey> = []
        var unreadable: UInt32 = 0
        var hitCap = false
    }

    func readSockets(_ list: ProcessList, sockets: [ProcessKey: SocketsReading], table _: ProcessTableState) -> Read {
        var read = Read()
        let holders = mayHold.values.reduce(into: Set(open.keys.map(\.process))) { $0.formUnion($1) }
        for reading in Self.firstReadings(list) {
            guard case let .success(facts) = reading.facts, facts.key.pid == reading.pid,
                  !readAfterExit.contains(facts.key)
            else { continue }
            // An owner not known, or another account's process holding a reported connection, cannot be used.
            let ownerUnknown = if case .unknown = facts.ownerUserID {
                true
            } else {
                false
            }
            if ownerUnknown || (facts.ownerUserID != .known(person) && holders.contains(facts.key)) {
                read.unreadable += 1
                continue
            }
            guard facts.ownerUserID == .known(person) else { continue }
            switch sockets[facts.key] {
            case let .complete(found)?: read.whole[facts.key] = found
            case .failed(.gone)?: read.goneAtRead.insert(facts.key)
            case .failed?: read.unreadable += 1
            case .stoppedAtCap?, .notRead?, nil: read.hitCap = true
            }
        }
        return read
    }

    /// The connected sockets of a process read whole, or `nil`, and whether the process is gone.
    static func connected(_ process: ProcessKey, _ read: Read) -> [SocketIdentity]? {
        read.whole[process]?.compactMap { SocketIdentity($0) }
    }

    static func isGone(_ process: ProcessKey, _ read: Read, _ list: ProcessList) -> Bool {
        if read.goneAtRead.contains(process) {
            return true
        }
        if case .gone = status(of: process, in: list) {
            return true
        }
        return false
    }

    /// Whether the look could not say whether the process holds a socket: not read whole, and not gone.
    static func unread(_ process: ProcessKey, _ read: Read, _ list: ProcessList) -> Bool {
        connected(process, read) == nil && !isGone(process, read, list)
    }

    /// The reported connections after a look: kept, handed on, kept for a holder that could not be read, or ended. A
    /// connection whose socket a process read whole holds was seen: sighted, last seen now. One kept only for holders
    /// the look could not read is not sighted, its last sighting as it was. A change of sighting is an update.
    mutating func carryOpen(
        _ read: Read,
        _ list: ProcessList,
        at moment: Date
    ) -> (open: [Open: ObservedConnection], events: [ConnectionEvent]) {
        let earliest = { (keys: [ProcessKey]) in
            keys.min { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }
        }
        var stillOpen: [Open: ObservedConnection] = [:]
        var events: [ConnectionEvent] = []
        for (key, record) in open {
            let readHolding = read.whole.keys.filter { Self.connected($0, read)?.contains(key.socket) == true }
            let unreadHolders = (mayHold[key.socket] ?? []).filter { Self.unread($0, read, list) }
            var kept = record
            kept.lastSeen = moment
            kept.sighted = true
            var unseen = record
            unseen.sighted = false
            let carried: (Open, ObservedConnection)
            if readHolding.contains(key.process) {
                carried = (key, kept)
            } else if Self.unread(key.process, read, list) {
                // Kept under the holder that reports it; seen if another holder read whole holds the socket.
                carried = (key, readHolding.isEmpty ? unseen : kept)
            } else if let holder = earliest(readHolding) {
                // Held by another holder: the one that started first.
                carried = (Open(process: holder, socket: key.socket), kept)
            } else if let holder = earliest(Array(unreadHolders)) {
                // A process known to hold it could not be read: the look cannot tell it ended.
                carried = (Open(process: holder, socket: key.socket), unseen)
                keptForUnreadHolder += 1
            } else {
                events.append(.ended(Self.ended(record, at: moment)))
                if record.sighted == false {
                    cases.insert("a connection ended while not sighted")
                }
                continue
            }
            stillOpen[carried.0] = carried.1
            if carried.1.sighted != record.sighted {
                events.append(.updated(carried.1))
                let change = carried.1.sighted == true ? "sighted again" : "no longer sighted"
                cases.insert("a connection \(change)")
            }
        }
        return (stillOpen, events)
    }

    mutating func connections(
        _ list: ProcessList,
        sockets: [ProcessKey: SocketsReading],
        at moment: Date,
        table: ProcessTableState
    ) -> (events: [ConnectionEvent], read: Read) {
        let read = readSockets(list, sockets: sockets, table: table)
        let room = max(0, limit - open.count)
        var (stillOpen, events) = carryOpen(read, list, at: moment)
        var candidates: [WaitingConnection] = []
        var stillWaiting: [Open: WaitingConnection] = [:]
        for (key, waiting) in waitingConnections {
            if let held = Self.connected(key.process, read) {
                if held.contains(key.socket) {
                    var again = waiting
                    again.lastSeen = moment
                    candidates.append(again)
                }
            } else if !Self.isGone(key.process, read, list) {
                stillWaiting[key] = waiting
            }
        }
        let taken = Set(stillOpen.keys.map(\.socket)).union(stillWaiting.keys.map(\.socket))
            .union(candidates.map(\.socket))
        candidates += Self.fresh(list, read, taken: taken, at: moment)
        for (index, candidate) in candidates.sorted(by: Self.admissionOrder).enumerated() {
            let key = Open(process: candidate.process, socket: candidate.socket)
            if index < room {
                let record = Self.record(candidate, at: moment)
                stillOpen[key] = record
                events.append(.appeared(record))
            } else {
                stillWaiting[key] = candidate
            }
        }
        mayHold = Dictionary(uniqueKeysWithValues: stillOpen.keys.map { key in
            let readHolding = read.whole.keys.filter { Self.connected($0, read)?.contains(key.socket) == true }
            return (key.socket, (mayHold[key.socket] ?? []).filter { Self.unread($0, read, list) }.union(readHolding))
        })
        open = stillOpen
        waitingConnections = stillWaiting
        return (events, read)
    }

    /// The connections the look saw for the first time, one per socket, under the holder that started first.
    static func fresh(
        _ list: ProcessList,
        _ read: Read,
        taken: Set<SocketIdentity>,
        at moment: Date
    ) -> [WaitingConnection] {
        var fresh: [WaitingConnection] = []
        for reading in firstReadings(list) {
            guard case let .success(facts) = reading.facts, let found = read.whole[facts.key] else { continue }
            for socket in found {
                guard let identity = SocketIdentity(socket), !taken.contains(identity) else { continue }
                let inbound = found.contains { listener in
                    let isWildcard = listener.local.address.octets.allSatisfy { $0 == 0 }
                    let sameFamily = listener.local.address.family == identity.local.address.family
                    let servesIPv4Too = listener.isDualStack && listener.local.address.family == .ipv6
                        && identity.local.address.family == .ipv4
                    return listener.state == .listening && listener.transport == identity.transport
                        && listener.local.port == identity.local.port
                        && (sameFamily && listener.local.address == identity.local.address
                            || isWildcard && (sameFamily || servesIPv4Too))
                }
                let sighting = WaitingConnection(
                    process: facts.key,
                    socket: identity,
                    direction: inbound ? .inbound : .outbound,
                    firstSeen: moment,
                    lastSeen: moment
                )
                if let index = fresh.firstIndex(where: { $0.socket == identity }) {
                    let other = fresh[index].process
                    if (facts.key.startMicroseconds, facts.key.pid) < (other.startMicroseconds, other.pid) {
                        fresh[index] = sighting
                    }
                } else {
                    fresh.append(sighting)
                }
            }
        }
        return fresh
    }

    static func record(_ candidate: WaitingConnection, at moment: Date) -> ObservedConnection {
        ObservedConnection(
            id: blankID,
            source: .sampling,
            process: .known(candidate.process),
            transport: candidate.socket.transport,
            local: .known(candidate.socket.local),
            remote: .known(candidate.socket.remote),
            direction: .known(candidate.direction),
            hostName: .unknown(.notCovered),
            bytes: .unknown(.notCovered),
            firstSeen: candidate.firstSeen,
            firstSeenIsStart: false,
            lastSeen: moment,
            end: nil,
            sighted: true
        )
    }

    static let blankID = ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))

    static func ended(_ record: ObservedConnection, at moment: Date) -> ObservedConnection {
        var final = record
        final.end = ConnectionEnd(time: moment, isExact: false)
        return final
    }

    static func admissionOrder(_ lhs: WaitingConnection, _ rhs: WaitingConnection) -> Bool {
        if lhs.firstSeen != rhs.firstSeen {
            return lhs.firstSeen < rhs.firstSeen
        }
        if lhs.process != rhs.process {
            return (lhs.process.pid, lhs.process.startMicroseconds) < (rhs.process.pid, rhs.process.startMicroseconds)
        }
        func bytes(_ endpoint: Endpoint) -> [UInt8] {
            [endpoint.address.family == .ipv4 ? 4 : 6] + endpoint.address.octets
                + [UInt8(endpoint.port >> 8), UInt8(endpoint.port & 0xFF)]
        }
        if lhs.socket.transport != rhs.socket.transport {
            return lhs.socket.transport.rawValue < rhs.socket.transport.rawValue
        }
        if lhs.socket.local != rhs.socket.local {
            return bytes(lhs.socket.local).lexicographicallyPrecedes(bytes(rhs.socket.local))
        }
        if lhs.socket.remote != rhs.socket.remote {
            return bytes(lhs.socket.remote).lexicographicallyPrecedes(bytes(rhs.socket.remote))
        }
        return lhs.socket.handle < rhs.socket.handle
    }
}
