// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

extension SamplingState {
    /// What one look did to the connection stream.
    struct ConnectionLook {
        var events: [ConnectionEvent]
        var unreadable: UInt32
        var hitCap: Bool
    }

    /// Compares the sockets a look read with the connections the stream has reported, and returns the look's
    /// connection events: the ends and the changes of sighting first, in the order the connections were reported, then
    /// the connections reported for the first time.
    ///
    /// A process counts as refused when the look was refused, or found not supported, any read of its sockets, even
    /// if it read others: the look then uses nothing of it, since what it could not read may be a connection still
    /// open or the listener that tells a connection's direction. A record that was read but did not check out is not
    /// such a read: the reader passes it over (`SocketRead`), and the process is read whole without it. It reports none
    /// of its new connections and ends none
    /// of its open ones, which stay open, their facts ageing, until a look reads the process whole or finds it gone.
    /// A process whose sockets the look read only up to a cap, or not at all, is kept the same way, and the span after
    /// the look is a gap (`fellBehind`). A process whose owner could not be read, and one that has left the person's
    /// scope while it holds reported connections, are kept the same way and counted as unreadable.
    mutating func compareConnections(
        _ processes: ProcessCensus,
        sockets: [ProcessKey: SocketsReading],
        at moment: Date
    ) -> ConnectionLook {
        let census = SocketCensus(
            processes,
            sockets: sockets,
            person: configuration.personUserID,
            readAfterExit: readAfterExit,
            holders: socketHolders.values.reduce(into: Set(open.keys.map(\.process))) { $0.formUnion($1) }
        )
        let room = max(0, configuration.openRecordLimit - open.count)
        var events: [ConnectionEvent] = []
        var nextOpen = carryOpen(census, at: moment, changes: &events)
        var (candidates, nextWaiting) = carryWaiting(census, at: moment)
        let known = Set(nextOpen.keys).union(nextWaiting.keys).union(candidates.keys)
        for sighting in newSightings(in: census, taken: Set(known.map(\.socket)), at: moment) {
            candidates[ConnectionKey(process: sighting.process, socket: sighting.socket)] = sighting
        }
        for (index, candidate) in candidates.values.sorted(by: Self.admissionOrder).enumerated() {
            let key = ConnectionKey(process: candidate.process, socket: candidate.socket)
            guard index < room else {
                nextWaiting[key] = candidate
                continue
            }
            let sequence = ids.issued
            let record = honest(admitted(candidate, at: moment))
            nextOpen[key] = OpenConnection(record: record, sequence: sequence)
            events.append(.appeared(record))
        }
        // Who may hold each open connection's socket now: whoever this look saw holding it, and whoever was known to
        // hold it and was not read.
        socketHolders = nextOpen.keys.reduce(into: [:]) { holders, key in
            let unread = (socketHolders[key.socket] ?? []).filter { census.isUnread($0) }
            holders[key.socket] = unread.union(census.holders(of: key.socket))
        }
        open = nextOpen
        waitingConnections = nextWaiting
        return ConnectionLook(events: events, unreadable: census.unreadable, hitCap: census.hitCap)
    }

    /// The reported connections: still held and kept, not read and kept as they were, handed on, or ended.
    ///
    /// A socket can be held by several processes, and one connection stands for it, under the holder that reports it.
    /// When that holder lets go (it is gone, or read whole without the socket) and another process is seen holding the
    /// socket, the connection continues under that holder, the one that started first: it neither ends nor begins
    /// again, and its record keeps the process that opened or accepted it and its first sighting.
    ///
    /// A connection ends only when a look could tell: while a process known to hold its socket (seen holding it, and
    /// not read since) is not read, the connection is kept under it, its last sighting ageing. It ends at the first
    /// look that read every such process and found none holding it.
    ///
    /// Whether it is sighted follows: a look that saw its socket, held by the process it stands under or by any other
    /// read whole, leaves it sighted and last seen then; a look that could not tell, every holder it knows of being one
    /// the look did not read whole, leaves it not sighted, its last sighting as it was. A change of sighting goes to
    /// `changes` as `updated`, with the ends.
    private func carryOpen(
        _ census: SocketCensus,
        at moment: Date,
        changes: inout [ConnectionEvent]
    ) -> [ConnectionKey: OpenConnection] {
        var nextOpen: [ConnectionKey: OpenConnection] = [:]
        for (key, connection) in open.sorted(by: { $0.value.sequence < $1.value.sequence }) {
            let carried: (key: ConnectionKey, connection: OpenConnection)
            switch census.status(of: key.process) {
            case let .read(sockets) where sockets.contains(key.socket):
                carried = (key, connection.seen(at: moment))
            case .unread:
                // Kept under the holder that reports it. Another holder read whole with the socket saw it.
                let seen = census.holder(of: key.socket) != nil
                carried = (key, seen ? connection.seen(at: moment) : connection.notSighted())
            case .read, .gone:
                if let holder = census.holder(of: key.socket) {
                    carried = (ConnectionKey(process: holder, socket: key.socket), connection.seen(at: moment))
                    break
                }
                let unread = (socketHolders[key.socket] ?? []).filter { census.isUnread($0) }
                if let holder = unread.min(by: Self.started) {
                    carried = (ConnectionKey(process: holder, socket: key.socket), connection.notSighted())
                    break
                }
                var final = connection.record
                final.end = ConnectionEnd(time: moment, isExact: false)
                changes.append(.ended(honest(final)))
                continue
            }
            nextOpen[carried.key] = carried.connection
            if carried.connection.record.sighted != connection.record.sighted {
                changes.append(.updated(honest(carried.connection.record)))
            }
        }
        return nextOpen
    }

    /// The connections waiting over the limit: still held and a candidate for admission, not read and still waiting,
    /// or ended while they waited and dropped, never reported.
    private func carryWaiting(
        _ census: SocketCensus,
        at moment: Date
    ) -> (candidates: [ConnectionKey: WaitingConnection], waiting: [ConnectionKey: WaitingConnection]) {
        var candidates: [ConnectionKey: WaitingConnection] = [:]
        var nextWaiting: [ConnectionKey: WaitingConnection] = [:]
        for (key, waiting) in waitingConnections {
            switch census.status(of: key.process) {
            case let .read(sockets) where sockets.contains(key.socket):
                var still = waiting
                still.lastSeen = moment
                candidates[key] = still
            case .unread:
                nextWaiting[key] = waiting
            case .read, .gone:
                break
            }
        }
        return (candidates, nextWaiting)
    }

    /// The connections a look saw for the first time: one per socket, under the holder that started first, and none
    /// for a socket an open or waiting connection already stands for.
    func newSightings(in census: SocketCensus, taken: Set<SocketIdentity>, at moment: Date) -> [WaitingConnection] {
        var chosen: [SocketIdentity: WaitingConnection] = [:]
        for facts in census.processes.identified {
            guard let list = census.lists[facts.key] else { continue }
            let listeners = list.filter { $0.state == .listening }
            for socket in list {
                guard let identity = SocketIdentity(socket), !taken.contains(identity) else { continue }
                if let other = chosen[identity], !Self.started(facts.key, before: other.process) {
                    continue
                }
                chosen[identity] = WaitingConnection(
                    process: facts.key,
                    socket: identity,
                    direction: DirectionRule.direction(
                        transport: identity.transport,
                        local: identity.local,
                        listeners: listeners
                    ),
                    firstSeen: moment,
                    lastSeen: moment
                )
            }
        }
        return Array(chosen.values)
    }

    /// The record of a connection reported for the first time at `moment`, from a new identifier: sighted, since the
    /// look or round that admits it saw it then.
    mutating func admitted(_ candidate: WaitingConnection, at moment: Date) -> ObservedConnection {
        ObservedConnection(
            id: ids.next(),
            source: configuration.connectionCapabilities.provider,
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

    /// A record held to the provider's connection table.
    func honest(_ connection: ObservedConnection) -> ObservedConnection {
        configuration.connectionCapabilities.honest(connection)
    }

    /// Whether one process started before another, by the start times in their keys, then by pid: which of several
    /// holders of one socket reports it.
    static func started(_ lhs: ProcessKey, before rhs: ProcessKey) -> Bool {
        (lhs.startMicroseconds, lhs.pid) < (rhs.startMicroseconds, rhs.pid)
    }
}

/// What one look read of the sockets of the person's processes, and what it can say about each process's sockets.
struct SocketCensus {
    /// What a look can say about the sockets of a process that holds, or held, a connection.
    enum Status {
        /// The look read every socket the process holds; these are its connected ones.
        case read(Set<SocketIdentity>)
        /// The process is gone.
        case gone
        /// The look did not read them all: refused, not supported, stopped at a cap, not the person's or not known to
        /// be, or the process itself could not be read.
        case unread
    }

    let processes: ProcessCensus
    /// Every socket of each process read whole.
    private(set) var lists: [ProcessKey: [SocketReading]] = [:]
    private var held: [ProcessKey: Set<SocketIdentity>] = [:]
    /// For each socket read, the holder that started first.
    private var firstHolders: [SocketIdentity: ProcessKey] = [:]
    /// For each socket read, every process read whole holding it.
    private var readHolders: [SocketIdentity: Set<ProcessKey>] = [:]
    private var goneAtRead: Set<ProcessKey> = []
    /// The processes the look could not use: the person's whose sockets were refused or not supported, those whose
    /// owner could not be read, and those of another account that hold connections the stream has reported.
    private(set) var unreadable: UInt32 = 0
    /// Whether a cap kept the look from reading some of the person's processes whole.
    private(set) var hitCap = false

    init(
        _ processes: ProcessCensus,
        sockets: [ProcessKey: SocketsReading],
        person: UInt32,
        readAfterExit: Set<ProcessKey>,
        holders: Set<ProcessKey>
    ) {
        self.processes = processes
        // A process the stream reported as exited is not read again: its connections ended with it.
        for facts in processes.identified where !readAfterExit.contains(facts.key) {
            switch facts.ownerUserID {
            case .known(person):
                note(sockets[facts.key] ?? .notRead, of: facts.key)
            case .known:
                // Out of the scope, as after an exec into a program that runs as another account: what it reported
                // stays open, ageing, until it is found gone.
                if holders.contains(facts.key) {
                    unreadable += 1
                }
            case .unknown:
                unreadable += 1
            }
        }
        for (process, sockets) in held {
            for socket in sockets {
                readHolders[socket, default: []].insert(process)
                if let other = firstHolders[socket], SamplingState.started(other, before: process) {
                    continue
                }
                firstHolders[socket] = process
            }
        }
    }

    /// The process seen holding a socket that started first, if the look saw any.
    func holder(of socket: SocketIdentity) -> ProcessKey? {
        firstHolders[socket]
    }

    /// Every process the look read whole holding a socket.
    func holders(of socket: SocketIdentity) -> Set<ProcessKey> {
        readHolders[socket] ?? []
    }

    /// Whether the look could not say whether the process holds a socket: not read whole, and not gone.
    func isUnread(_ process: ProcessKey) -> Bool {
        if case .unread = status(of: process) {
            return true
        }
        return false
    }

    /// Notes what the look read of one of the person's processes' sockets.
    private mutating func note(_ reading: SocketsReading, of process: ProcessKey) {
        switch reading {
        case let .complete(list):
            lists[process] = list
            held[process] = Set(list.compactMap(SocketIdentity.init))
        case .stoppedAtCap, .notRead:
            hitCap = true
        case .failed(.gone):
            goneAtRead.insert(process)
        case .failed:
            unreadable += 1
        }
    }

    func status(of process: ProcessKey) -> Status {
        if let sockets = held[process] {
            return .read(sockets)
        }
        if goneAtRead.contains(process) {
            return .gone
        }
        if case .gone = processes.status(of: process) {
            return .gone
        }
        return .unread
    }
}
