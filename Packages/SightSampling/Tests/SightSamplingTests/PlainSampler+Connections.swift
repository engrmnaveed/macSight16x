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
        let holders = Set(open.keys.map(\.process))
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

    mutating func connections(
        _ list: ProcessList,
        sockets: [ProcessKey: SocketsReading],
        at moment: Date,
        table: ProcessTableState
    ) -> (events: [ConnectionEvent], read: Read) {
        let read = readSockets(list, sockets: sockets, table: table)
        let room = max(0, limit - open.count)
        var events: [ConnectionEvent] = []
        var stillOpen: [Open: ObservedConnection] = [:]
        for (key, record) in open {
            let holds = Self.connected(key.process, read)?.contains(key.socket)
            if holds == nil, !Self.isGone(key.process, read, list) {
                stillOpen[key] = record
                continue
            }
            // Held still, or by another holder: the one that started first.
            let holder = holds == true ? key.process : read.whole.keys.filter { process in
                Self.connected(process, read)?.contains(key.socket) == true
            }.min { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }
            if let holder {
                var kept = record
                kept.lastSeen = moment
                stillOpen[Open(process: holder, socket: key.socket)] = kept
            } else {
                events.append(.ended(Self.ended(record, at: moment)))
            }
        }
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
                    listener.state == .listening && listener.transport == identity.transport
                        && listener.local.port == identity.local.port
                        && listener.local.address.family == identity.local.address.family
                        && (listener.local.address == identity.local.address
                            || listener.local.address.octets.allSatisfy { $0 == 0 })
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
            end: nil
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
