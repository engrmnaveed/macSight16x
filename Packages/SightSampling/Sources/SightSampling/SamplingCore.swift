// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// Everything the sampling provider decides, as one pure value: the schedule, the pass, which looks read whole, what
/// signatures to ask for, and each subscriber's buffer (architecture §16.9).
///
/// The provider (`SamplingProvider`) only reads the clock, runs the reads off its actor, waits, and hands the results
/// here. So every rule is tested here on scripted values, with no clock, thread or system call:
/// - `beginLook(at:)` asks the schedule (`LookScheduler`) and plans the reads (`WholeScanRule`); `nil` when no look may
///   begin, which changes nothing;
/// - `completeLook(_:read:signing:)` runs the pass on what was read and the signatures known, gives every subscriber
///   the look's events, and says which signatures to ask for, with what budget (`FirstPass`), and what to forget;
/// - each subscriber has a bounded buffer (`SubscriberBuffer`), and asks for its next event when it is ready.
public struct SamplingCore: Sendable {
    /// The most socket records of every family one look reads: a look that reaches it is capped, and the span after it
    /// is a gap (`fellBehind`).
    public static let defaultSocketLimit = 16384

    /// The pass and what it holds.
    public internal(set) var state: SamplingState

    /// The schedule.
    public private(set) var scheduler = LookScheduler()

    /// The stream's clock: the wall-clock time read once at the start, and the continuous time elapsed since.
    public let time: StreamTime

    /// The most socket records one look reads.
    public let socketLimit: Int

    /// The most events held for one subscriber: the open-record limit, the gap and marker that bracket a resync, and
    /// the one event more a resync restates, a connection stream's latest look or that a process stream's first pass
    /// is over; `ProviderStream.bufferLimit` for a real stream.
    public var bufferLimit: Int {
        state.configuration.openRecordLimit + 3
    }

    /// What the latest completed look did, in counts.
    public private(set) var latestLook: LookReport?

    /// Whether every process of the first look has been asked who signed its program.
    public private(set) var firstPass = FirstPass()

    /// What the fork watch watches and polls, and what it has done.
    public internal(set) var forkWatch: ForkWatchState

    /// When the round of the fork watch under way began, from the start, or `nil` when none is under way.
    public internal(set) var watchRoundBegan: Duration?

    /// Whether a round of the fork watch is under way: no look begins until it ends, nor a round during a look.
    public var isWatchRoundUnderWay: Bool {
        watchRoundBegan != nil
    }

    /// Whether rounds wait for a look to complete: the latest look did not, its process list having failed. No round
    /// runs until one does, and the notices stay with the watch meanwhile. The look that completes sends the gap over
    /// the failure, from the last completed look or the latest round before the failure; a round in between would
    /// start that gap at itself and leave the failure in no gap, since no gap starts before a round's events (§16.2).
    public internal(set) var roundsWaitForLook = false

    /// Whether a look that came due waits for the round under way (`noteLookWaitsForRound(at:)`).
    var lookWaitsForRound = false

    /// When the notices that wait with the watch were first left there for want of budget, while they still wait.
    var noticesHeldBackSince: Duration?

    /// Whether the provider has a fork watch that can watch: without one, looks ask it to watch nothing and no round
    /// is ever due.
    public let watchesForks: Bool

    /// When the latest look or round that sent its events began, on the continuous clock from the start: a round
    /// begins only after it, so its moment comes after every moment the stream has reported.
    var lastEmittedElapsed: Duration?

    /// When the latest look that completed began, on the continuous clock from the start.
    var lastCompletedLookElapsed: Duration?

    private var wholeScans = WholeScanRule()
    private var baseline: ProcessBaseline?
    var connectionBuffers: [UInt64: SubscriberBuffer<ConnectionEvent>] = [:]
    var processBuffers: [UInt64: SubscriberBuffer<ProcessEvent>] = [:]

    /// Makes the core of a provider that has not looked yet.
    public init(
        configuration: SamplingConfiguration,
        time: StreamTime,
        socketLimit: Int = defaultSocketLimit,
        table: ProcessTableState = ProcessTableState(),
        forkWatch: ForkWatchState = ForkWatchState(),
        watchesForks: Bool = true
    ) {
        state = SamplingState(configuration: configuration, table: table)
        self.time = time
        self.socketLimit = max(1, socketLimit)
        self.forkWatch = forkWatch
        self.watchesForks = watchesForks
    }
}

// MARK: - The schedule

public extension SamplingCore {
    /// Notes what the connection seam asks for, at `elapsed` on the continuous clock from the start.
    mutating func setConnectionAttention(_ attention: Attention, at elapsed: Duration) {
        scheduler.setConnectionAttention(attention, at: elapsed)
    }

    /// Notes what the process seam asks for.
    mutating func setProcessAttention(_ attention: Attention, at elapsed: Duration) {
        scheduler.setProcessAttention(attention, at: elapsed)
    }

    /// Notes that the person turned the provider off at `elapsed`, and returns the processes the fork watch is to stop
    /// watching.
    @discardableResult
    mutating func switchOff(at elapsed: Duration) -> [ProcessKey] {
        scheduler.switchOff()
        // Notices held back for want of budget waited until now: that time is counted before they are let go.
        if let since = noticesHeldBackSince {
            forkWatch.counts.noticesHeldBackFor += max(.zero, elapsed - since)
            noticesHeldBackSince = nil
        }
        return forkWatch.stopAll()
    }

    /// Notes that the provider was turned on for the first time at `elapsed`: its first look stays due at once.
    mutating func noteTurnedOn(at elapsed: Duration) {
        scheduler.noteTurnedOn(at: elapsed)
    }

    /// Notes that the person turned it on again at `elapsed`.
    mutating func switchOn(at elapsed: Duration) {
        scheduler.switchOn(at: elapsed)
    }

    /// When the next look should begin, from the start, or `nil` when none is due: a look is under way, or the
    /// provider is off.
    func nextDue() -> Duration? {
        scheduler.nextDue()
    }

    /// Begins a look at `elapsed`, the time just read from the clock, and plans its reads; `nil`, with nothing
    /// changed, when no look may begin then, a round of the fork watch under way among the reasons: the provider waits
    /// for the round to end, so the look's moment comes after the round's.
    mutating func beginLook(at elapsed: Duration) -> LookPlan? {
        guard !isWatchRoundUnderWay else {
            noteLookWaitsForRound(at: elapsed)
            return nil
        }
        guard let start = scheduler.beginLook(at: elapsed) else { return nil }
        let isWhole = wholeScans.isWhole(slot: start.slot, hasBaseline: baseline != nil)
        return LookPlan(
            start: start,
            isWholeScan: isWhole,
            baseline: isWhole ? nil : baseline,
            personUserID: state.configuration.personUserID,
            socketLimit: socketLimit
        )
    }

    /// Notes that the look under way ended at `elapsed`.
    mutating func endLook(at elapsed: Duration) {
        scheduler.endLook(at: elapsed)
    }

    /// Notes that a round of the fork watch that held the look now due ended at `elapsed`.
    internal mutating func noteRoundHeldLook(until elapsed: Duration) {
        scheduler.noteRoundHeldLook(until: elapsed)
    }
}

// MARK: - A look

public extension SamplingCore {
    /// Runs the pass on what the look read and what the signature checks found, gives every subscriber the look's
    /// events, and says which signatures to ask for. A look whose list failed sends nothing and asks for nothing.
    mutating func completeLook(_ plan: LookPlan, read: LookRead, signing: SigningResults) -> LookCompletion {
        if case let .success(scan) = read.processes {
            baseline = scan.baseline
            if plan.isWholeScan {
                wholeScans.noteWholeScan(at: plan.start.slot)
            }
        }
        let found = LookFindings(
            processes: read.processes.map(\.list), signing: signing.signatures, sockets: read.sockets
        )
        let moment = time.moment(afterElapsed: plan.start.elapsed)
        // The exits each process subscriber has still to be given keep their records in the table, with the chain of
        // parents above them, so its resync can put them in ancestor order (§16.2).
        let ends = processBuffers.values.reduce(into: Set<ProcessKey>()) { $0.formUnion($1.endsHeld) }
        let outcome = state.look(
            at: moment,
            causes: plan.start.causes,
            found: found,
            keeping: ends,
            keepingExits: !processBuffers.isEmpty
        )
        var requests: [SigningRequest] = []
        if outcome.isCompleted {
            // Each subscriber is given the look's events, then `lookedAt`, in the call that moved the latest look: the
            // provider answers `capabilities()` before or after it, never between. That the first pass is over comes
            // after the look's process events too, which carry the last signature.
            var told = outcome
            told.connectionEvents.append(.lookedAt(moment))
            let isFirstPassOver = firstPass.endsWithLook(state, unreadable: signing.unreadable)
            told.processEvents += isFirstPassOver ? [.firstPassEnded(moment)] : []
            deliver(told)
            requests = Self.signingRequests(found, focus: plan.start.attention.focus)
            (lastEmittedElapsed, lastCompletedLookElapsed) = (plan.start.elapsed, plan.start.elapsed)
        }
        // A look that did not complete leaves its gap to the next that does: no round until then. (A look whose moment
        // is not after the stream's latest, which a clock that moves on does not give, leaves its causes the same way.)
        roundsWaitForLook = !outcome.isCompleted
        if case let .success(scan) = read.processes, outcome.isCompleted {
            latestLook = LookReport(
                wasWholeScan: plan.isWholeScan,
                processesListed: scan.list.processes.count,
                readWhole: scan.readWhole,
                unchanged: scan.unchanged,
                socketsRead: read.socketsRead,
                socketsUnclassified: read.socketsUnclassified,
                processEvents: outcome.processEvents.count,
                connectionEvents: outcome.connectionEvents.count,
                signingRequests: requests.count,
                counts: outcome.counts
            )
        }
        let interval = plan.start.interval
        return LookCompletion(
            outcome: outcome,
            signingRequests: requests,
            signingBudget: firstPass.isOver ? .proposed(for: interval) : .firstPass(for: interval),
            watchStops: refocus(after: plan, outcome)
        )
    }

    /// What the fork watch watches follows each look: the focus in force, and what the stream now reports running.
    /// Returns the processes to stop watching.
    private mutating func refocus(after plan: LookPlan, _ outcome: LookOutcome) -> [ProcessKey] {
        if scheduler.isSwitchedOff {
            return forkWatch.stopAll()
        }
        guard watchesForks, outcome.isCompleted else { return [] }
        let focus = plan.start.attention.focus
        return forkWatch.refocus(
            focus,
            running: state.running,
            exited: focus.isEmpty ? [] : state.table.exitedKeys.compactMap(state.table.process),
            personUserID: state.configuration.personUserID
        )
    }

    /// Gives every subscriber a look's or a round's events. Each buffer is taken out while it is changed, so its
    /// storage is not copied: changing it in place while the dictionary's keys were being walked copied every event a
    /// subscriber had not taken, at every look and round.
    internal mutating func deliver(_ outcome: LookOutcome) {
        if !outcome.connectionEvents.isEmpty {
            for key in Array(connectionBuffers.keys) {
                guard var buffer = connectionBuffers.removeValue(forKey: key) else { continue }
                buffer.append(outcome.connectionEvents)
                connectionBuffers[key] = buffer
            }
        }
        if !outcome.processEvents.isEmpty {
            for key in Array(processBuffers.keys) {
                guard var buffer = processBuffers.removeValue(forKey: key) else { continue }
                buffer.append(outcome.processEvents)
                processBuffers[key] = buffer
            }
        }
    }

    /// The signatures a look wants: every process it identified whose path it read, ranked by `SigningOrder` with the
    /// focus of the attention in force and the processes the look saw holding an Internet socket.
    internal static func signingRequests(_ found: LookFindings, focus: Set<ProcessKey>) -> [SigningRequest] {
        guard case let .success(list) = found.processes else { return [] }
        var holders: Set<ProcessKey> = []
        for (key, reading) in found.sockets {
            switch reading {
            case let .complete(sockets) where !sockets.isEmpty, let .stoppedAtCap(sockets) where !sockets.isEmpty:
                holders.insert(key)
            case .complete, .stoppedAtCap, .failed, .notRead:
                break
            }
        }
        return SigningOrder.requests(
            for: list.processes.compactMap { try? $0.facts.get() },
            focus: focus,
            socketHolders: holders
        )
    }
}

// MARK: - Subscribers and capabilities

public extension SamplingCore {
    /// What the connection provider can tell now.
    var connectionCapabilities: ProviderCapabilities {
        state.connectionCapabilities(interval: scheduler.intervalInForce)
    }

    /// What the process provider can tell now.
    var processCapabilities: ProcessCapabilities {
        state.processCapabilities(interval: scheduler.intervalInForce)
    }

    /// Starts a connection stream for subscriber `id`: its opening, the latest completed look ended by the marker.
    mutating func subscribeConnections(_ id: UInt64) {
        connectionBuffers[id] = SubscriberBuffer(
            opening: state.connectionOpening(),
            start: state.resyncMoment(orStart: time.base),
            limit: bufferLimit
        )
    }

    /// Starts a process stream for subscriber `id`, the same way; once the first pass is over, that follows the marker.
    mutating func subscribeProcesses(_ id: UInt64) {
        processBuffers[id] = SubscriberBuffer(
            opening: state.processOpening() + firstPassRestated(),
            start: state.resyncMoment(orStart: time.base),
            limit: bufferLimit
        )
    }

    /// Forgets subscriber `id` and everything held for it.
    mutating func unsubscribe(_ id: UInt64) {
        connectionBuffers[id] = nil
        processBuffers[id] = nil
    }

    /// Whether subscriber `id` of either stream exists.
    func isSubscribed(_ id: UInt64) -> Bool {
        connectionBuffers[id] != nil || processBuffers[id] != nil
    }

    /// Whether subscriber `id` has an event to take now.
    func hasEvent(for id: UInt64) -> Bool {
        connectionBuffers[id]?.hasNext ?? processBuffers[id]?.hasNext ?? false
    }

    /// The next connection event for subscriber `id`, or `nil` when it has none yet. A subscriber that fell behind
    /// gets its gap and resync here, made from what the provider holds now.
    mutating func nextConnectionEvent(for id: UInt64) -> ConnectionEvent? {
        // Taken out while it is changed, so its storage is not copied.
        guard var buffer = connectionBuffers.removeValue(forKey: id) else { return nil }
        let event = buffer.next(
            moment: state.resyncMoment(orStart: time.base),
            openNow: { state.connectionsOpenNow() },
            order: { $0 },
            closingRun: { state.latestLookRestated() }
        )
        connectionBuffers[id] = buffer
        return event
    }

    /// The next process event for subscriber `id`, or `nil` when it has none yet.
    mutating func nextProcessEvent(for id: UInt64) -> ProcessEvent? {
        guard var buffer = processBuffers.removeValue(forKey: id) else { return nil }
        let event = buffer.next(
            moment: state.resyncMoment(orStart: time.base),
            openNow: { state.processesRunningNow() },
            order: { state.processResyncOrder($0) },
            afterRun: { firstPassRestated() }
        )
        processBuffers[id] = buffer
        return event
    }

    /// That the first pass is over, as it follows the marker of a run made now: nothing until it is.
    private func firstPassRestated() -> [ProcessEvent] {
        firstPass.isOver ? [.firstPassEnded(state.resyncMoment(orStart: time.base))] : []
    }

    /// How many records subscriber `id`'s buffer counts it as holding open.
    internal func heldRecords(for id: UInt64) -> Int {
        connectionBuffers[id]?.heldCount ?? processBuffers[id]?.heldCount ?? 0
    }

    /// How many events subscriber `id`'s buffer stores, delivered ones not yet dropped included.
    internal func storedEvents(for id: UInt64) -> Int {
        connectionBuffers[id]?.storedCount ?? processBuffers[id]?.storedCount ?? 0
    }

    /// How many events wait for subscriber `id`.
    func pendingEvents(for id: UInt64) -> Int {
        connectionBuffers[id]?.pendingCount ?? processBuffers[id]?.pendingCount ?? 0
    }

    /// How many times subscriber `id` has fallen behind.
    func timesFellBehind(_ id: UInt64) -> Int {
        connectionBuffers[id]?.timesFellBehind ?? processBuffers[id]?.timesFellBehind ?? 0
    }
}
