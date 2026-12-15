// SPDX-License-Identifier: Apache-2.0

/// What the client reads of every message, for the counts each one gets.
struct MessageFacts: Sendable, Equatable {
    var kind = EventKind.processStart
    /// The message's version. A sequence number it does not carry (`SequenceFields`) is never read.
    var version: UInt32 = 0
    var kindSequence: UInt64 = 0
    var clientSequence: UInt64 = 0
    /// Minutes since the client started (`MinuteClock`).
    var minute: UInt64 = 0
}

/// Minutes since a start, from two readings of the same nanosecond clock. Both readings are handed in.
enum MinuteClock {
    static let nanosecondsPerMinute: UInt64 = 60_000_000_000

    /// Minutes from `start` to `now`; zero if `now` is earlier.
    static func minute(start: UInt64, now: UInt64) -> UInt64 {
        now >= start ? (now - start) / nanosecondsPerMinute : 0
    }
}

/// The spike's bounds.
struct Capacities: Sendable, Equatable {
    var processes = ProcessTable.standardCapacity
    var minutes = MinuteRing.standardCapacity
    var permissionChanges = 512
    var startupItems = 128

    static let standard = Capacities()
}

/// What a report is stamped with: readings the client takes, handed in.
struct ReportContext: Sendable, Equatable {
    var osVersion = OSVersionRecord()
    var buildStamp: UInt64 = 0
    var written = ClockRecord()
    var clientStarted = ClockRecord()
}

/// Everything the client counts. One value, held by the client under one lock; every `note` call and the lineage's
/// calls touch fixed fields and the tables made at start, allocate nothing and do no I/O, so they can run in the
/// handler. `report` allocates and is called once a minute, outside the handler.
struct SpikeState: Sendable {
    /// The number of message versions counted apart; the last slot counts every version from there up.
    static let versionSlots = 32

    private struct KindState: Sendable {
        var sequence = SequenceGapCounter()
        var events: UInt64 = 0
        var withoutSequence: UInt64 = 0
        var handling = Log2Histogram()
    }

    private struct ClientState: Sendable {
        var sequence = SequenceGapCounter()
        var withoutSequence: UInt64 = 0
        var startOutcomes = Array(repeating: UInt64(0), count: NewClientOutcome.ordered.count)
        var setupRefusals = Array(repeating: UInt64(0), count: SetupStep.ordered.count)
        var firstMessage: ClockRecord?
    }

    var lineage: Lineage
    private(set) var minutes: MinuteRing
    private(set) var permissionChanges: BoundedLog<PermissionChangeRecord>
    private(set) var startupItems: BoundedLog<StartupItemRecord>
    private(set) var fileOpens = FileOpenGrid()
    private var kinds = Array(repeating: KindState(), count: EventKind.ordered.count)
    private var clients = Array(repeating: ClientState(), count: ClientRole.ordered.count)
    /// Messages by version (`S6Report.messageVersions`).
    private(set) var versionCounts = Array(repeating: UInt64(0), count: SpikeState.versionSlots)
    /// The latest sample of the client's own use.
    private(set) var costSample = ClientCostRecord()

    init(capacities: Capacities = .standard) {
        lineage = Lineage(capacity: capacities.processes)
        minutes = MinuteRing(capacity: capacities.minutes)
        permissionChanges = BoundedLog(capacity: capacities.permissionChanges)
        startupItems = BoundedLog(capacity: capacities.startupItems)
    }

    /// Counts a message: its kind, its version, and the events lost before it by both of its sequence numbers.
    mutating func noteMessage(_ message: MessageFacts) {
        let kind = message.kind.position
        let client = message.kind.client.position
        versionCounts[min(Int(message.version), Self.versionSlots - 1)] &+= 1
        kinds[kind].events &+= 1
        var lostByKind: UInt64 = 0
        if SequenceFields.hasKindSequence(version: message.version) {
            lostByKind = kinds[kind].sequence.observe(message.kindSequence)
        } else {
            kinds[kind].withoutSequence &+= 1
        }
        var lostByClient: UInt64 = 0
        if SequenceFields.hasClientSequence(version: message.version) {
            lostByClient = clients[client].sequence.observe(message.clientSequence)
        } else {
            clients[client].withoutSequence &+= 1
        }
        minutes.withRow(at: message.minute) { row in
            row.events.add(1, to: message.kind)
            row.lost.add(lostByKind, to: message.kind)
            row.lostByClient.add(lostByClient, to: message.kind.client)
        }
    }

    /// Counts the time the handler took over one message.
    mutating func noteHandling(_ kind: EventKind, nanoseconds: UInt64, minute: UInt64) {
        kinds[kind.position].handling.record(nanoseconds)
        minutes.withRow(at: minute) { $0.handling.record(nanoseconds) }
    }

    /// Keeps the time of a client's first message, once.
    mutating func noteFirstMessage(_ client: ClientRole, at clock: ClockRecord) {
        if clients[client.position].firstMessage == nil {
            clients[client.position].firstMessage = clock
        }
    }

    /// Counts the answer to a request for a new client. A new client starts its sequence numbers again, so on success
    /// every counter of that client is marked as a new start, never a loss.
    mutating func noteStartAttempt(_ client: ClientRole, outcome: NewClientOutcome, minute: UInt64) {
        clients[client.position].startOutcomes[outcome.position] &+= 1
        guard outcome == .success else {
            return
        }
        clients[client.position].sequence.markNewStart()
        for kind in client.kinds {
            kinds[kind.position].sequence.markNewStart()
        }
        minutes.withRow(at: minute) { $0.newStarts.add(1, to: client) }
    }

    mutating func noteSetupRefusal(_ client: ClientRole, step: SetupStep) {
        clients[client.position].setupRefusals[step.position] &+= 1
    }

    mutating func notePermissionChange(_ record: PermissionChangeRecord) {
        permissionChanges.append(record)
    }

    mutating func noteStartupItem(_ record: StartupItemRecord) {
        startupItems.append(record)
    }

    mutating func noteFileOpen(target: WatchTarget, access: FileAccess, opener: ProcessBucket) {
        fileOpens.add(target: target, access: access, opener: opener)
    }

    /// Keeps a sample of the client's own use, in its minute's row and as the latest.
    mutating func noteCost(_ cost: ClientCostRecord, minute: UInt64) {
        costSample = cost
        minutes.withRow(at: minute) { row in
            row.cost = cost
            row.costSampled = true
        }
    }

    /// One client's counts as a report holds them. Allocates.
    func clientRecord(_ client: ClientRole) -> ClientRecord {
        let state = clients[client.position]
        return ClientRecord(
            client: client,
            startOutcomes: NewClientOutcome.ordered.map { OutcomeCount(
                outcome: $0,
                count: state.startOutcomes[$0.position]
            ) },
            setupRefusals: SetupStep.ordered
                .map { SetupRefusalCount(step: $0, count: state.setupRefusals[$0.position]) },
            newStarts: state.sequence.starts,
            lost: state.sequence.lost,
            notAscending: state.sequence.notAscending,
            withoutSequence: state.withoutSequence,
            firstMessage: state.firstMessage
        )
    }

    /// One kind's counts as a report holds them. Allocates.
    func kindRecord(_ kind: EventKind) -> KindRecord {
        let state = kinds[kind.position]
        return KindRecord(
            kind: kind,
            client: kind.client,
            events: state.events,
            lost: state.sequence.lost,
            notAscending: state.sequence.notAscending,
            withoutSequence: state.withoutSequence,
            handling: state.handling.record
        )
    }
}
