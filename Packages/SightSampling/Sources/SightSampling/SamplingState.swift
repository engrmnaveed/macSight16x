// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// The sampling provider's pass: what it knows after a look, and how the next look turns into the events of both
/// streams (architecture §16.2).
///
/// Pure: given the state after the previous look, what the new look found, the look's moment and the causes the
/// schedule saw, `look(at:causes:found:)` produces the look's process and connection events, the new state and the
/// counts. It calls nothing and reads no clock. It keeps the stream contract:
/// - every event of a look carries the look's one moment, the time the look began; a process's event comes before its
///   descendants', exits included;
/// - a process is identified by its `ProcessKey`, so a pid that went to a new process is the old key's exit and then
///   the new key's report, in that order;
/// - a record says only what a look saw: what a look could not read stays as it was, its facts ageing, and is ended
///   only by a look that finds it, or its process, gone;
/// - at most `SamplingConfiguration.openRecordLimit` records are open on each stream; a record over it waits, and is
///   admitted at a later look, oldest first by first sighting, stamped with the admitting look's moment;
/// - a connection's direction is inferred once, at first sight (`DirectionRule`);
/// - the provider's own gaps follow `GapRules`, and no resync follows them.
public struct SamplingState: Sendable, Equatable {
    /// What the pass is set up with.
    public let configuration: SamplingConfiguration

    /// The process table the provider keeps from its own process stream: what the lineage resolver reads, and the
    /// parent links the order of a look follows.
    public internal(set) var table: ProcessTableState

    /// The moment of the last look that sent its events, capped or not: the latest look, which the connection
    /// capabilities report and each subscriber is told of (`ConnectionEvent.lookedAt`). A round never moves it, nor a
    /// look that failed. `nil` before the first.
    public private(set) var lastCompletedLook: Date?

    /// The moment of the last round of the fork watch that sent its events, or `nil` before the first.
    public internal(set) var lastWatchRound: Date?

    /// The counts of the last completed look, or `nil` before the first.
    public private(set) var latestCounts: LookCounts?

    /// The running processes the stream has reported, as they stand: `lastSeen` is the last look that saw each.
    var running: [ProcessKey: ObservedProcess] = [:]
    /// Running processes seen but not reported, waiting over the limit.
    var waiting: [ProcessKey: ObservedProcess] = [:]
    /// For each process of either that has a path, the identifier of the program read beside it, where one was read.
    var programIdentifiers: [ProcessKey: UUID] = [:]
    /// The open connections the stream has reported, as they stand.
    var open: [ConnectionKey: OpenConnection] = [:]
    /// Open connections seen but not reported, waiting over the limit.
    var waitingConnections: [ConnectionKey: WaitingConnection] = [:]
    /// For the socket of each open connection, the processes last known to hold it: seen holding it at a look, and
    /// not read since.
    var socketHolders: [SocketIdentity: Set<ProcessKey>] = [:]
    var ids: ConnectionIDs
    /// What went wrong since the last completed look that the next one must report, on each stream.
    var pendingProcessCauses: SpanCauses = []
    /// Keys the stream reported as exited that a look read alive again: never reported again until a look's list shows
    /// their pid free or held by another key, even once the table has let their exit go.
    var readAfterExit: Set<ProcessKey> = []
    /// How many of them the latest look read alive.
    var readAfterExitCount = 0
    var pendingConnectionCauses: SpanCauses = []
    /// The parents of processes rounds put to wait since the last look or round that changed the table: held by the
    /// next one. A round, which cannot tell what a whole list tells, keeps what the last look had the table hold and
    /// only adds to it.
    var unheldWaitingParents: Set<ProcessKey> = []
    /// For each of the person's processes a round read whole since the last look, the connected sockets it held then:
    /// a round that reads the same again has nothing to compare for it.
    var roundSockets: [ProcessKey: Set<SocketIdentity>] = [:]

    /// A reported connection, with the order it was reported in.
    struct OpenConnection: Sendable, Equatable {
        var record: ObservedConnection
        var sequence: UInt64

        /// The connection as a look or a round that saw its socket at `moment` leaves it: sighted, last seen then.
        func seen(at moment: Date) -> OpenConnection {
            var seen = self
            seen.record.lastSeen = moment
            seen.record.sighted = true
            return seen
        }

        /// The connection as a look that could not tell leaves it: not sighted, its last real sighting kept.
        func notSighted() -> OpenConnection {
            var unseen = self
            unseen.record.sighted = false
            return unseen
        }
    }

    /// Makes the state of a provider that has not looked yet, keeping its processes in `table`.
    public init(configuration: SamplingConfiguration, table: ProcessTableState = ProcessTableState()) {
        self.configuration = configuration
        self.table = table
        ids = ConnectionIDs(base: configuration.connectionIDBase)
    }

    /// The latest moment the stream reported at a look or a round of the fork watch, or `nil` before the first look.
    public var latestMoment: Date? {
        switch (lastCompletedLook, lastWatchRound) {
        case let (look?, round?): max(look, round)
        case let (look?, nil): look
        case let (nil, round?): round
        case (nil, nil): nil
        }
    }

    /// The running processes the stream has reported, as they stand, in order of pid and start time.
    public var runningProcesses: [ObservedProcess] {
        running.values.sorted(by: Self.processOrder)
    }

    /// The running processes waiting over the limit, not reported, in order of pid and start time.
    public var processesWaiting: [ObservedProcess] {
        waiting.values.sorted(by: Self.processOrder)
    }

    /// The open connections the stream has reported, as they stand, in the order they were reported.
    public var openConnections: [ObservedConnection] {
        open.values.sorted { $0.sequence < $1.sequence }.map(\.record)
    }

    /// The open connections waiting over the limit, not reported, in the order they would be admitted.
    public var connectionsWaiting: [WaitingConnection] {
        waitingConnections.values.sorted(by: Self.admissionOrder)
    }

    /// Turns one look into the events of both streams.
    ///
    /// `moment` is the look's one time, the moment it began, from `StreamTime`. `causes` is what the schedule saw go
    /// wrong since the look before (`LookStart.causes`). A look whose process list failed sends nothing and does not
    /// complete: the next completed look sends the gap, `sourceFailed`, from the last completed look to itself. A look
    /// whose moment is not after the last completed look's is not a look of its own: it sends nothing, changes
    /// nothing, and leaves its causes to the next, so the stream's times never go back and two looks never share a
    /// moment.
    ///
    /// `keeping` names exited processes whose final records a subscriber has still to be given, and `keepingExits`
    /// says that this look's exits will be held for subscribers too: the table keeps their records, and so the chain
    /// of parents above them, until they are given, so a resync can put them in ancestor order however long the
    /// subscriber takes.
    public mutating func look(
        at moment: Date,
        causes: SpanCauses,
        found: LookFindings,
        keeping kept: Set<ProcessKey> = [],
        keepingExits: Bool = false
    ) -> LookOutcome {
        if let latestMoment, moment <= latestMoment {
            pendingProcessCauses.formUnion(causes)
            pendingConnectionCauses.formUnion(causes)
            return .notCompleted
        }
        guard case let .success(list) = found.processes else {
            pendingProcessCauses.formUnion(causes.union(.sourceFailed))
            pendingConnectionCauses.formUnion(causes.union(.sourceFailed))
            return .notCompleted
        }
        let census = ProcessCensus(list) { keepingPath($0) }
        // A round of the fork watch since the last look sent events stamped after it: no gap starts before them.
        let processGap = GapRules.gap(
            lastCompletedLook: lastCompletedLook,
            notBefore: lastWatchRound,
            look: moment,
            causes: pendingProcessCauses.union(causes)
        )
        let connectionGap = GapRules.gap(
            lastCompletedLook: lastCompletedLook,
            notBefore: lastWatchRound,
            look: moment,
            causes: pendingConnectionCauses.union(causes)
        )
        let processEvents = (processGap.map { [ProcessEvent.gap($0)] } ?? [])
            + compareProcesses(census, signing: found.signing, at: moment)
        // A process waiting over the limit is not in the table, but its chain of parents must stay whole until it is
        // reported, so the order of the look that admits it follows the chain the stream's subscribers know. An exit
        // is not let go either in a look that cannot tell whether that process is still there, so a process reported
        // as exited that is still read alive keeps its record for its children to find. All are held before the look's
        // events move the table's clock, with the parents of what this look reports for the first time, so nothing
        // expires in the look that needs it; once the events are in, the table names those itself. The exits a
        // subscriber has still to be given are held the same way, this look's among them when subscribers will hold
        // them, so the chain of parents above each stays whole until it is given.
        let held = waiting.values.compactMap(\.parent.knownKey)
            + table.exitedKeys.filter { census.mayStillBe($0) } + kept
            + (keepingExits ? processEvents.filter(\.isExit).compactMap(\.processKey) : [])
        let reported = processEvents.compactMap { event -> ProcessKey? in
            if case let .appeared(process) = event {
                process.parent.knownKey
            } else {
                nil
            }
        }
        var released = table.hold(held + reported)
        for event in processEvents {
            released += table.apply(event)
        }
        released += table.hold(held)
        unheldWaitingParents = []
        roundSockets = [:]
        let connections = compareConnections(census, sockets: found.sockets, at: moment)
        return LookOutcome(
            processEvents: processEvents,
            connectionEvents: (connectionGap.map { [ConnectionEvent.gap($0)] } ?? []) + connections.events,
            isCompleted: true,
            counts: complete(census, connections, at: moment),
            released: released
        )
    }

    /// Notes that the look at `moment` completed, and returns its counts.
    private mutating func complete(
        _ census: ProcessCensus,
        _ connections: ConnectionLook,
        at moment: Date
    ) -> LookCounts {
        let counts = LookCounts(
            unreadableProcesses: connections.unreadable,
            unidentifiedProcesses: UInt32(clamping: census.unidentified),
            processesReadAfterExit: UInt32(clamping: readAfterExitCount),
            connectionsOverLimit: UInt32(clamping: waitingConnections.count),
            processesOverLimit: UInt32(clamping: waiting.count),
            processListHitCap: !census.isComplete,
            socketsHitCap: connections.hitCap
        )
        lastCompletedLook = moment
        latestCounts = counts
        // A cut process list costs both streams a gap. The cap on sockets costs none: the looks go on, and the status
        // says when some programs went unread (`LookLimit`).
        pendingProcessCauses = census.isComplete ? [] : .hitCap
        pendingConnectionCauses = pendingProcessCauses
        return counts
    }
}

extension SamplingState {
    /// Processes by pid, then start time.
    static func processOrder(_ lhs: ObservedProcess, _ rhs: ObservedProcess) -> Bool {
        keyOrder(lhs.key, rhs.key)
    }

    static func keyOrder(_ lhs: ProcessKey, _ rhs: ProcessKey) -> Bool {
        (lhs.pid, lhs.startMicroseconds) < (rhs.pid, rhs.startMicroseconds)
    }

    /// The order waiting connections are admitted in: oldest first by first sighting, then by process and socket, so
    /// that the choice does not depend on the order a reader listed them in.
    static func admissionOrder(_ lhs: WaitingConnection, _ rhs: WaitingConnection) -> Bool {
        if lhs.firstSeen != rhs.firstSeen {
            return lhs.firstSeen < rhs.firstSeen
        }
        if lhs.process != rhs.process {
            return keyOrder(lhs.process, rhs.process)
        }
        return SocketIdentity.precedes(lhs.socket, rhs.socket)
    }
}
