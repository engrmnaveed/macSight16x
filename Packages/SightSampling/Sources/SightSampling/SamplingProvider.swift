// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// The sampling provider: the connection and process provider that needs nothing from Apple, serving both seams from
/// one look at a time (architecture §16.9).
///
/// It decides nothing itself: every rule is `SamplingCore`'s. It reads the clock, sleeps until the next look is due,
/// runs the look's reads on its read queue, off its own actor and the shared pool, hands what they read to the core
/// with the signatures known so far, drives the signing queue, and gives each subscriber its events when it asks.
/// - **The timer** follows the schedule's rules: a look begins only at or after `nextDue()`; a due time at or before
///   now is now; it sleeps on the continuous clock until the start plus the due time, the wait clamped at zero, asking
///   for `timerLeeway`, under the schedule's tolerance; it reads `nextDue()` again after every change of attention,
///   being turned on, and the end of a look; and it passes `beginLook` the time just read from the clock, never the due
///   time. A begin the schedule refuses (`nil`) changes nothing: the timer is set again.
/// - **Signatures.** Each look passes what the checks found so far into the pass, has the signing queue forget what
///   the table let go of, and plans the checks the look wants (`SigningOrder`) within the budget the core gives: the
///   first pass's until that is over (`FirstPass`), then the ordinary one. The look never waits for a check.
/// - **Subscribers.** Each call to `events()` is a new subscriber with a buffer of its own (`SubscriberBuffer`), made
///   when it first asks: its opening is the latest completed look, at once. A subscriber that stops asking falls
///   behind, bounded, and is told what it lost when it asks again. A stream ends when its task is cancelled; the
///   buffer goes when the stream does.
///
/// - **The fork watch** (`ForkWatch`) watches the focus processes and their descendants. A notice wakes it; it runs a
///   round (`WatchRoundReading`) on the same read queue as soon as no look is under way, and polls each child it found
///   on a timer of its own, never the look's. A look waits for a round under way to end before it begins, and no round
///   begins while a look is under way or waits: notices received during a look are taken when it ends. After a look
///   that failed, none begins until a look completes, so that look's gap covers the failure.
/// - **Its status** (`status`): whether a look or a round is under way and since when, whether it is overdue, and its
///   counts, answered while reads are under way, so a provider stuck in a read shows as stuck, never as quiet.
///
/// It looks only once turned on (`switchOn()`), and stops when turned off (`switchOff()`): the look after it is turned
/// on again sends a gap, `switchedOff`, over the time it was off.
public actor SamplingProvider: ConnectionProvider, ProcessProvider {
    /// How much later than asked the timer may fire: a fifth of the schedule's tolerance at one second, so a look that
    /// coalesces with other wakeups is still on time.
    public static let timerLeeway: Duration = GapRules.wakeTolerance(for: LookScheduler.watchedInterval) / 5

    /// How much later than asked the fork watch's poll timer may fire. It adds to the time between two reads of a
    /// child, and so to the shortest connection the watch is sure to see (`ForkPolling`): it is kept small.
    public static let pollLeeway: Duration = .milliseconds(1)

    var core: SamplingCore
    let processes: any ProcessReader
    let sockets: any SocketReader
    let signing: any SigningPlanner
    let queue: any SamplingReadQueue
    let clock: any SamplingClock
    private var registrations: [ObjectIdentifier: Registration] = [:]
    private var waiters: [UInt64: CheckedContinuation<Void, Never>] = [:]
    private var nextSubscriber: UInt64 = 0
    private var wake: Task<Void, Never>?
    /// Which timer is the one set now: each timer carries the number it was set with, and one that fires after another
    /// was set in its place does nothing.
    private var wakeNumber: UInt64 = 0
    private var hasStarted = false
    var isOn = false
    // The fork watch's state on the actor (`SamplingProvider+ForkWatch.swift`).
    let forkWatch: any ForkWatch
    /// Whether the fork watch's rounds are being run now.
    var isPumping = false
    /// Whether the watch woke the provider for notices it has not taken yet: left with the watch while the budget is
    /// spent, they wake it no more, so the poll timer is set to take them.
    var noticesWaiting = false
    /// Whether a round's reads are under way: a look waits for them.
    var roundInFlight = false
    /// Looks waiting for a round to end; no round begins while one waits.
    var lookWaiters: [CheckedContinuation<Void, Never>] = []
    var looksWaiting = 0
    var poll: Task<Void, Never>?
    var pollDeadline: Duration?
    var pollNumber: UInt64 = 0
    /// Where a round's reads run: off the actor and the shared pool, as a look's do, but at a priority that lets a
    /// round read a child within its short life.
    let roundQueue: any SamplingReadQueue

    /// The origin and the synchronous stamp clock shared by the two streams.
    public nonisolated let streamStart: Date
    public nonisolated let streamTime: @Sendable () -> Date
    private var draining: [CheckedContinuation<Void, Never>] = []

    /// How many looks have completed.
    public private(set) var looksCompleted = 0

    /// Makes a provider that reads through these seams and tells time by `clock`, which it reads once now for the
    /// stream's base. It does not look until it is turned on.
    public init(
        configuration: SamplingConfiguration,
        processes: any ProcessReader,
        sockets: any SocketReader,
        signing: any SigningPlanner,
        queue: any SamplingReadQueue,
        clock: any SamplingClock,
        socketLimit: Int = SamplingCore.defaultSocketLimit,
        forkWatch: any ForkWatch = NoForkWatch(),
        forkWatchState: ForkWatchState = ForkWatchState(),
        roundQueue: (any SamplingReadQueue)? = nil
    ) {
        let time = StreamTime(reading: clock)
        streamStart = time.base
        streamTime = { time.moment(at: clock.continuousTime()) }
        core = SamplingCore(
            configuration: configuration,
            time: time,
            socketLimit: socketLimit,
            forkWatch: forkWatchState,
            watchesForks: forkWatch.isAvailable
        )
        self.processes = processes
        self.sockets = sockets
        self.signing = signing
        self.queue = queue
        self.clock = clock
        self.forkWatch = forkWatch
        self.roundQueue = roundQueue ?? queue
    }

    /// What the provider is doing now and what it has counted, for the service that shows it: whether a look or a round
    /// is under way and since when, whether it is overdue, and the counts beside the unreadable processes.
    ///
    /// A look, a round and a signature check all read off this actor. Their locks cover only work in memory.
    public var status: SamplingStatus {
        var status = core.status(at: elapsed(), isOn: isOn, looksCompleted: looksCompleted)
        status.signingPaused = signing.results().isPaused
        return status
    }

    /// What the fork watch has done, in counts only.
    public var forkWatchCounts: ForkWatchCounts {
        core.forkWatch.counts
    }

    /// What the latest completed look did, in counts only.
    public var latestLook: LookReport? {
        core.latestLook
    }

    /// The pass's state now, for tests and measurements.
    public var state: SamplingState {
        core.state
    }

    /// How many subscribers the provider holds buffers for.
    public var subscriberCount: Int {
        registrations.count
    }
}

// MARK: - The seams

public extension SamplingProvider {
    func capabilities() -> ProviderCapabilities {
        core.connectionCapabilities
    }

    func capabilities() -> ProcessCapabilities {
        core.processCapabilities
    }

    nonisolated func events() -> AsyncStream<ConnectionEvent> {
        let subscription = Subscription(provider: self, stream: .connections)
        return AsyncStream { await subscription.provider.nextConnectionEvent(for: subscription) }
    }

    nonisolated func events() -> AsyncStream<ProcessEvent> {
        let subscription = Subscription(provider: self, stream: .processes)
        return AsyncStream { await subscription.provider.nextProcessEvent(for: subscription) }
    }

    func setConnectionAttention(_ attention: Attention) {
        core.setConnectionAttention(attention, at: elapsed())
        arm()
    }

    func setProcessAttention(_ attention: Attention) {
        core.setProcessAttention(attention, at: elapsed())
        arm()
    }

    /// Starts looking, or starts again after `switchOff()`.
    func switchOn() {
        guard !isOn else { return }
        if hasStarted {
            core.switchOn(at: elapsed())
        } else {
            core.noteTurnedOn(at: elapsed())
            forkWatch.setWake { [weak self] in
                // A child lives tens of milliseconds: its round runs at the default priority, above the looks'.
                Task(priority: .medium) { await self?.noticesArrived() }
            }
        }
        hasStarted = true
        isOn = true
        arm()
    }

    /// Stops looking until `switchOn()`. A look or a round under way finishes.
    func switchOff() {
        guard isOn else { return }
        isOn = false
        stopWatching(core.switchOff(at: elapsed()))
        disarm()
        disarmPoll()
    }

    /// For shutdown. Nothing can begin again, but an admitted look or round can still be on its read queue.
    func stopAndWait() async {
        switchOff()
        while core.isLookUnderWay || roundInFlight {
            await withCheckedContinuation { draining.append($0) }
        }
    }
}

// MARK: - Looks

extension SamplingProvider {
    /// The time now on the continuous clock, from the provider's start.
    func elapsed() -> Duration {
        core.time.elapsed(at: clock.continuousTime())
    }

    /// Sets the timer for the next look due, in place of any set before; none when no look is due.
    func arm() {
        disarm()
        guard isOn, let due = core.nextDue() else { return }
        let deadline = core.time.origin + max(.zero, due)
        let number = wakeNumber
        wake = Task { [weak self, clock] in
            do {
                try await clock.sleep(until: deadline, tolerance: Self.timerLeeway)
            } catch {
                return
            }
            await self?.fired(number)
        }
    }

    /// Cancels the timer set now, if any. A timer that has already fired and waits to look finds another number set,
    /// and does nothing.
    func disarm() {
        wake?.cancel()
        wake = nil
        wakeNumber &+= 1
    }

    /// The timer set with `number` fired. If another was set in its place meanwhile, that one is the timer and this
    /// does nothing: it neither looks nor lets go of the one set now, which would leave that one running, unseen, to
    /// wake the provider once more. Otherwise it is no longer the timer, and the look begins.
    func fired(_ number: UInt64) async {
        guard number == wakeNumber else { return }
        // This task is no longer the timer: setting the timer again during the look must not cancel it.
        wake = nil
        await look()
    }

    /// One look: begin it at the time just read, read off the actor, run the pass, drive the signing queue, end it,
    /// give subscribers their events, and set the timer again.
    func look() async {
        // A round under way ends first, so the look's moment comes after it; the core notes that the look waited.
        while roundInFlight {
            core.noteLookWaitsForRound(at: elapsed())
            looksWaiting += 1
            await withCheckedContinuation { lookWaiters.append($0) }
            looksWaiting -= 1
        }
        guard isOn, let plan = core.beginLook(at: elapsed()) else {
            arm()
            // A look that waited for a round may begin no look: the notices that came in meanwhile, which woke no one
            // since others waited, are still served before the next look.
            await runRounds()
            return
        }
        let read = await queue.perform { [processes, sockets] in
            LookReading.read(plan, processes: processes, sockets: sockets)
        }
        let completion = core.completeLook(plan, read: read, signing: signing.results())
        signing.forget(completion.released)
        if isOn, !completion.signingRequests.isEmpty {
            signing.plan(completion.signingRequests, budget: completion.signingBudget)
        }
        core.endLook(at: elapsed())
        stopWatching(completion.watchStops)
        if completion.outcome.isCompleted {
            looksCompleted += 1
        }
        dropReleasedSubscribers()
        wakeWaiters()
        arm()
        // The notices the fork watch received during the look are taken now.
        await runRounds()
    }
}

// MARK: - Subscribers

extension SamplingProvider {
    /// A subscriber the provider knows: the subscription that owns it, while it lives, and its number in the core.
    struct Registration {
        weak var owner: Subscription?
        let id: UInt64
    }

    /// The next connection event for a subscriber, waiting until there is one; `nil` once its task is cancelled.
    func nextConnectionEvent(for subscription: Subscription) async -> ConnectionEvent? {
        let id = register(subscription)
        while !Task.isCancelled {
            if let event = core.nextConnectionEvent(for: id) {
                return event
            }
            await waitForEvents(id)
        }
        return nil
    }

    /// The next process event for a subscriber, waiting until there is one; `nil` once its task is cancelled.
    func nextProcessEvent(for subscription: Subscription) async -> ProcessEvent? {
        let id = register(subscription)
        while !Task.isCancelled {
            if let event = core.nextProcessEvent(for: id) {
                return event
            }
            await waitForEvents(id)
        }
        return nil
    }

    /// The subscriber's number, made with its opening the first time it asks. A number is never used twice, and an
    /// identifier left by a subscription that is gone is not taken for a new one.
    func register(_ subscription: Subscription) -> UInt64 {
        let key = ObjectIdentifier(subscription)
        if let known = registrations[key] {
            if known.owner === subscription {
                return known.id
            }
            core.unsubscribe(known.id)
        }
        let id = nextSubscriber
        nextSubscriber += 1
        registrations[key] = Registration(owner: subscription, id: id)
        switch subscription.stream {
        case .connections: core.subscribeConnections(id)
        case .processes: core.subscribeProcesses(id)
        }
        return id
    }

    /// Waits until the subscriber has an event, or its task is cancelled.
    func waitForEvents(_ id: UInt64) async {
        guard core.isSubscribed(id), !core.hasEvent(for: id) else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.resumeWaiter(id) }
        }
    }

    /// Lets a waiting subscriber go on.
    func resumeWaiter(_ id: UInt64) {
        waiters.removeValue(forKey: id)?.resume()
    }

    /// Lets every waiting subscriber that has an event go on.
    func wakeWaiters() {
        draining.forEach { $0.resume() }
        draining.removeAll()
        for id in waiters.keys where core.hasEvent(for: id) {
            resumeWaiter(id)
        }
    }

    /// Forgets a subscriber whose stream is gone, unless its identifier went to a new subscription meanwhile.
    func release(_ key: ObjectIdentifier) {
        guard let known = registrations[key], known.owner == nil else { return }
        registrations[key] = nil
        core.unsubscribe(known.id)
        resumeWaiter(known.id)
    }

    /// Forgets every subscriber whose stream is gone.
    func dropReleasedSubscribers() {
        for (key, known) in registrations where known.owner == nil {
            registrations[key] = nil
            core.unsubscribe(known.id)
            resumeWaiter(known.id)
        }
    }
}
