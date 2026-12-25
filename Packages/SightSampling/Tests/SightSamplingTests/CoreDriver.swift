// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// Drives a `SamplingCore` look by look on made-up findings, as the provider does, with no clock or thread.
struct CoreDriver {
    var core: SamplingCore

    init(
        limit: Int = ProviderStream.openRecordLimit,
        socketLimit: Int = SamplingCore.defaultSocketLimit,
        table: ProcessTableState = ProcessTableState(),
        forkWatch: ForkWatchState = ForkWatchState()
    ) {
        core = SamplingCore(
            configuration: Fixture.configuration(limit: limit),
            time: StreamTime(base: Fixture.start, origin: .zero),
            socketLimit: socketLimit,
            table: table,
            forkWatch: forkWatch
        )
    }

    static func elapsed(_ seconds: Double) -> Duration {
        .milliseconds(Int64((seconds * 1000).rounded()))
    }

    /// A look at `seconds` that reads these processes, each of the person's with the sockets given or none.
    @discardableResult
    mutating func look(
        at seconds: Double,
        _ facts: [ProcessFacts],
        sockets: [ProcessKey: SocketsReading] = [:],
        signatures: [ProcessKey: SignatureReading] = [:],
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> LookCompletion? {
        look(
            at: seconds, Fixture.list(facts), of: facts, sockets: sockets,
            signing: SigningResults(signatures: signatures), sourceLocation: sourceLocation
        )
    }

    /// The same, with all that the signature checks found, and with the list as the look read it: these processes, and
    /// what it could not tell.
    @discardableResult
    mutating func look(
        at seconds: Double,
        _ list: Result<ProcessList, ReadFailure>,
        of facts: [ProcessFacts],
        sockets: [ProcessKey: SocketsReading] = [:],
        signing: SigningResults,
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> LookCompletion? {
        guard let plan = core.beginLook(at: Self.elapsed(seconds)) else {
            Issue.record("The look at \(seconds) s was refused", sourceLocation: sourceLocation)
            return nil
        }
        let found = Fixture.findings(facts, sockets: sockets)
        let read = LookRead(
            processes: list.map { list in
                ProcessScan(list: list, baseline: ProcessBaseline(), readWhole: list.processes.count, unchanged: 0)
            },
            sockets: found.sockets,
            socketsRead: 0
        )
        let completion = core.completeLook(plan, read: read, signing: signing)
        core.endLook(at: Self.elapsed(seconds) + .milliseconds(10))
        return completion
    }

    /// A look at `seconds` whose process list could not be read: it sends nothing and does not complete.
    @discardableResult
    mutating func failedLook(at seconds: Double, sourceLocation: SourceLocation = #_sourceLocation) -> LookCompletion? {
        guard let plan = core.beginLook(at: Self.elapsed(seconds)) else {
            Issue.record("The look at \(seconds) s was refused", sourceLocation: sourceLocation)
            return nil
        }
        let read = LookRead(processes: .failure(.notSupported), sockets: [:], socketsRead: 0)
        let completion = core.completeLook(plan, read: read, signatures: [:])
        core.endLook(at: Self.elapsed(seconds) + .milliseconds(10))
        return completion
    }

    /// A round of the fork watch at `seconds`, read through these seams, that ends at `endedAt` seconds (a millisecond
    /// after it began unless given); with `lookTriesAt`, a look tries to begin then, while the round is under way, and
    /// waits for it. `nil` when no round may begin.
    @discardableResult
    mutating func round(
        at seconds: Double,
        processes: some ProcessReader,
        sockets: some SocketReader = LimitedSockets([:]),
        watch: some ForkWatch,
        notices: [ForkNotice] = [],
        signatures: [ProcessKey: SignatureReading] = [:],
        endedAt: Double? = nil,
        lookTriesAt: Double? = nil
    ) -> WatchRoundCompletion? {
        core.noteForkNotices(ForkNotices(notices: notices, dropped: 0))
        guard let plan = core.beginWatchRound(at: Self.elapsed(seconds)) else { return nil }
        if let lookTriesAt, core.beginLook(at: Self.elapsed(lookTriesAt)) != nil {
            Issue.record("A look began during a round")
        }
        let read = WatchRoundReading.read(plan, processes: processes, sockets: sockets, watch: watch)
        return core.completeWatchRound(
            plan,
            read: read,
            signatures: signatures,
            endedAt: Self.elapsed(endedAt ?? seconds + 0.001)
        )
    }
}

extension SamplingCore {
    /// Completes a look whose signature checks found these signatures, and no program that could not be read.
    mutating func completeLook(
        _ plan: LookPlan,
        read: LookRead,
        signatures: [ProcessKey: SignatureReading]
    ) -> LookCompletion {
        completeLook(plan, read: read, signing: SigningResults(signatures: signatures))
    }
}

/// One subscriber of a core: what it took, run through the stream's audit.
struct ConnectionSubscriber {
    let id: UInt64
    var audit = ConnectionStreamAudit(capabilities: .sampling)
    var taken: [ConnectionEvent] = []
    /// What it holds open, as it applies what it takes.
    var held: Set<ConnectionID> = []
    var resyncing: Set<ConnectionID>?
    /// The latest look its stream told it of.
    var latestLook: Date?

    init(_ id: UInt64, in driver: inout CoreDriver) {
        self.id = id
        driver.core.subscribeConnections(id)
    }

    /// Takes at most `count` events.
    @discardableResult
    mutating func take(_ count: Int = .max, from driver: inout CoreDriver) -> [ConnectionEvent] {
        var events: [ConnectionEvent] = []
        while events.count < count, let event = driver.core.nextConnectionEvent(for: id) {
            audit.check(event)
            apply(event)
            events.append(event)
        }
        taken += events
        return events
    }

    mutating func apply(_ event: ConnectionEvent) {
        switch event {
        case let .appeared(connection), let .updated(connection):
            if resyncing != nil {
                resyncing?.insert(connection.id)
            } else {
                held.insert(connection.id)
            }
        case let .ended(connection):
            if resyncing == nil {
                held.remove(connection.id)
            }
        case let .gap(gap):
            if gap.reason.startsResync {
                resyncing = []
            }
        case .resynchronized:
            held = resyncing ?? held
            resyncing = nil
        case let .lookedAt(moment):
            // The only way a reader learns how far the provider has looked.
            latestLook = moment
        }
    }
}

/// One process subscriber of a core.
struct ProcessSubscriber {
    let id: UInt64
    var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
    var taken: [ProcessEvent] = []
    /// What it holds as running, as it applies what it takes.
    var held: Set<ProcessKey> = []
    var resyncing: Set<ProcessKey>?
    /// The moment its stream last told it the first pass was over at.
    var firstPassEnded: Date?

    init(_ id: UInt64, in driver: inout CoreDriver) {
        self.id = id
        driver.core.subscribeProcesses(id)
    }

    @discardableResult
    mutating func take(_ count: Int = .max, from driver: inout CoreDriver) -> [ProcessEvent] {
        var events: [ProcessEvent] = []
        while events.count < count, let event = driver.core.nextProcessEvent(for: id) {
            audit.check(event)
            apply(event)
            events.append(event)
        }
        taken += events
        return events
    }

    mutating func apply(_ event: ProcessEvent) {
        switch event {
        case let .appeared(process), let .changed(process):
            if resyncing != nil {
                resyncing?.insert(process.key)
            } else {
                held.insert(process.key)
            }
        case let .exited(process):
            if resyncing == nil {
                held.remove(process.key)
            }
        case let .gap(gap):
            if gap.reason.startsResync {
                resyncing = []
            }
        case .resynchronized:
            held = resyncing ?? held
            resyncing = nil
        case let .firstPassEnded(moment):
            firstPassEnded = moment
        }
    }
}
