// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The app's source of agent sessions: an actor that owns the subscription to the process provider, the process table,
/// the attribution memory and the session engine, and serves the seam to every reader (`SessionSource`;
/// actors-and-agents §4, "The seam").
///
/// - **The subscription.** It reads the provider's stream from its opening on. When that stream ends, observing has
///   stopped: it tells the engine at once (`SessionEngine.beginOpening(after:)`, with the reason `sourceFailed`), so
///   readers are told nothing is known since the last moment observed (`SessionEvent.notObserving`); it waits
///   `SessionServiceTiming.resubscribeAfter` on its clock and subscribes again. The new opening is read as a resync
///   after a gap, and readers are given that gap once the engine has read it.
/// - **Settling.** The engine works a moment out when the next moment begins. When no event has come for
///   `SessionServiceTiming.quietAfter` on its clock while it waits on the provider's stream, the stream has gone quiet,
///   and it settles the moment under way, so that what it changed is published without waiting for the next look;
///   after a change of registry file too, which applies only once the moment is settled. It never settles while it is
///   away from the stream, sending attention, when events of the moment may wait there. A settle while an event of
///   that moment could still come is counted (`SessionCounts.eventsAfterSettle`).
/// - **Attention.** It asks the provider to watch the agent processes of the sessions going on, combined with whether
///   a screen is watching (`setWatched(_:)`), so that the fork watch catches the short-lived children they start. It
///   sends a new attention only when it changes, one at a time, the latest last. The attention holds process keys only.
/// - **Readers.** Each call to `events()` is a new reader, which joins when it first asks: its opening is every session
///   kept now, and it gets no history. A reader whose task is cancelled is let go at once; one that stops asking falls
///   behind at `ProviderStream.bufferLimit` events, and costs nothing more.
/// - **Its life.** It runs from `start` until `stop()`, whether or not anyone reads it: its tasks hold it.
public actor SessionService<Recognizer: SessionAgentRecognizer>: SessionSource {
    private let provider: any ProcessProvider
    private let clock: ServiceClock
    private let timing: SessionServiceTiming
    private var seam: SessionSeam<Recognizer>

    private var pump: Task<Void, Never>?
    private var quietTask: Task<Void, Never>?
    /// When the stream counts as quiet, on the clock: the quiet time after the latest event or change of file.
    private var quietAt: Duration = .zero
    /// Whether the pump waits on the provider's stream: the only time a quiet stream may be settled.
    private var isParked = false
    private var isStopped = false
    /// Events taken from the provider, the quiet task's wakes, its settles, and attention sends ended, for tests.
    private var taken = ServiceCounter()
    private var quietWakes = ServiceCounter()
    private var settles = ServiceCounter()
    private var attentionRounds = ServiceCounter()
    private var readerWaits = ServiceCounter()

    private var attentionSent: Attention?
    private var isSendingAttention = false

    private var nextReader: UInt64 = 0
    private var registrations: [ObjectIdentifier: Registration] = [:]
    /// The tasks that wait for an event, a reader's: more than one only when tasks share its stream, which they should
    /// not; each is let go when an event comes, and all but one wait again.
    private var waiters: [UInt64: [CheckedContinuation<Void, Never>]] = [:]

    /// Starts a service over `provider`: reads its capabilities, makes the engine and subscribes. It runs until
    /// `stop()`.
    ///
    /// - `began` is when the app began resolving processes, on the wall clock process start times come from.
    /// - `home` is the rule made with the account's real home folder.
    /// - `projectIDs` gives the identifiers of new projects.
    public static func start(
        provider: some ProcessProvider,
        recognizer: Recognizer,
        began: Date,
        home: ProjectRule,
        projectIDs: some ProjectIDSource = RandomProjectIDs(),
        limits: SessionEngineLimits = SessionEngineLimits(),
        clock: some Clock<Duration> = ContinuousClock(),
        timing: SessionServiceTiming = SessionServiceTiming()
    ) async -> SessionService {
        await start(
            provider: provider, recognizer: recognizer, began: began, home: home,
            bufferLimit: ProviderStream.bufferLimit, projectIDs: projectIDs, limits: limits, clock: clock,
            timing: timing
        )
    }

    /// The same, with a reader's buffer limit of the test's choosing.
    static func start(
        provider: some ProcessProvider,
        recognizer: Recognizer,
        began: Date,
        home: ProjectRule,
        bufferLimit: Int,
        projectIDs: some ProjectIDSource = RandomProjectIDs(),
        limits: SessionEngineLimits = SessionEngineLimits(),
        clock: some Clock<Duration> = ContinuousClock(),
        timing: SessionServiceTiming = SessionServiceTiming()
    ) async -> SessionService {
        let capabilities = await provider.capabilities()
        let engine = SessionEngine(
            recognizer: recognizer,
            began: began,
            home: home,
            startsAreExact: startsAreExact(capabilities),
            projectIDs: projectIDs,
            limits: limits
        )
        let service = SessionService(
            provider: provider,
            clock: ServiceClock(clock),
            timing: timing,
            seam: SessionSeam(engine: engine, bufferLimit: bufferLimit)
        )
        await service.beginReading()
        return service
    }

    private init(
        provider: some ProcessProvider,
        clock: ServiceClock,
        timing: SessionServiceTiming,
        seam: SessionSeam<Recognizer>
    ) {
        self.provider = provider
        self.clock = clock
        self.timing = timing
        self.seam = seam
    }

    /// Whether a provider with these capabilities reports every start and exit as it happens: it has no interval, and
    /// its coverage of starts and exits is exact for every account.
    public static func startsAreExact(_ capabilities: ProcessCapabilities) -> Bool {
        capabilities.interval == nil && capabilities.sameUser.startAndExit == .exact
            && capabilities.otherAccounts.startAndExit == .exact
    }

    /// Stops reading the provider. Every reader's stream ends. The service lives until this is called, whether or not
    /// anyone holds it: its own tasks hold it.
    public func stop() {
        isStopped = true
        pump?.cancel()
        quietTask?.cancel()
        pump = nil
        quietTask = nil
        for id in Array(waiters.keys) {
            resumeWaiter(id)
        }
        for continuation in taken.releaseAll() + quietWakes.releaseAll() + settles.releaseAll()
            + attentionRounds.releaseAll() + readerWaits.releaseAll()
        {
            continuation.resume()
        }
    }

    /// Changes the recognizer, as when the registry file is refreshed. It applies once the moment under way is settled:
    /// at once if the stream stays quiet.
    public func replaceRecognizer(_ recognizer: Recognizer) async {
        seam.replaceRecognizer(recognizer)
        afterChange()
        noteActivity()
        await sendAttention()
    }

    /// Says whether a screen that shows sessions or processes is watching.
    public func setWatched(_ isWatched: Bool) async {
        seam.isWatched = isWatched
        await sendAttention()
    }

    public func snapshot() -> SessionSnapshot {
        seam.snapshot()
    }

    public func attribution(of process: ProcessKey) -> SessionAttribution {
        seam.attribution(of: process)
    }

    /// A new reader's stream. One task iterates it: tasks that share one stream share one reader, and each event goes
    /// to one of them.
    public nonisolated func events() -> AsyncStream<SessionEvent> {
        let subscription = SessionSubscription(service: self)
        return AsyncStream { await subscription.service.nextEvent(for: subscription) }
    }
}

// MARK: - The provider's stream

extension SessionService {
    private func beginReading() {
        pump = Task { await self.read() }
    }

    /// Reads the provider's stream, and subscribes again whenever it ends, until stopped. When a stream ends, observing
    /// has stopped: readers are told at once, before the wait to subscribe again.
    private func read() async {
        while !Task.isCancelled, !isStopped {
            var stream = provider.events().makeAsyncIterator()
            while true {
                isParked = true
                let next = await stream.next()
                isParked = false
                guard let event = next, !isStopped else { break }
                take(event)
                await sendAttention()
            }
            guard !Task.isCancelled, !isStopped else { return }
            seam.beginOpening(after: .sourceFailed)
            afterChange()
            do {
                try await clock.sleep(until: clock.elapsed() + timing.resubscribeAfter)
            } catch {
                return
            }
        }
    }

    private func take(_ event: ProcessEvent) {
        seam.apply(event)
        afterChange()
        noteActivity()
        resume(taken.increment())
    }

    /// Settles once no event has come for the quiet time: one task, which waits again while events keep coming.
    private func noteActivity() {
        quietAt = clock.elapsed() + timing.quietAfter
        guard quietTask == nil, !isStopped else { return }
        quietTask = Task { await self.settleWhenQuiet() }
    }

    /// Waits until the quiet time has passed since the latest event with the pump waiting on the provider's stream,
    /// then settles. While the pump is away from the stream (sending attention), events of the moment may wait there:
    /// it waits the quiet time again.
    private func settleWhenQuiet() async {
        while clock.elapsed() < quietAt || !isParked {
            if clock.elapsed() >= quietAt {
                quietAt = clock.elapsed() + timing.quietAfter
            }
            do {
                try await clock.sleep(until: quietAt)
            } catch {
                quietTask = nil
                return
            }
            guard !isStopped else { return }
            resume(quietWakes.increment())
        }
        quietTask = nil
        seam.settle()
        resume(settles.increment())
        afterChange()
        await sendAttention()
    }

    /// Lets readers with an event go on.
    private func afterChange() {
        for id in Array(waiters.keys) where seam.hasEvent(for: id) {
            resumeWaiter(id)
        }
    }

    /// Sends the provider the attention the seam asks for, if it changed: one at a time, and once a send ends, the
    /// attention is read again, so the latest is the last sent.
    private func sendAttention() async {
        guard !isSendingAttention else { return }
        isSendingAttention = true
        while !isStopped {
            let wanted = seam.attention
            if wanted == attentionSent {
                break
            }
            attentionSent = wanted
            await provider.setProcessAttention(wanted)
        }
        isSendingAttention = false
        resume(attentionRounds.increment())
    }

    private func resume(_ continuations: [CheckedContinuation<Void, Never>]) {
        for continuation in continuations {
            continuation.resume()
        }
    }

    /// How many events the service has taken from the provider, for tests.
    var eventsTaken: Int {
        taken.count
    }

    /// How many times the service settled a quiet stream, for tests.
    var quietSettles: Int {
        settles.count
    }

    /// Waits until the service has taken `count` events from the provider, for tests.
    func waitUntilTaken(_ count: Int) async {
        await withCheckedContinuation { continuation in
            taken.wait(for: count, continuation)?.resume()
        }
    }

    /// Waits until the service has settled a quiet stream `count` times, for tests.
    func waitUntilQuietSettles(_ count: Int) async {
        await withCheckedContinuation { continuation in
            settles.wait(for: count, continuation)?.resume()
        }
    }

    /// Waits until the quiet task has woken `count` times, for tests.
    func waitUntilQuietWakes(_ count: Int) async {
        await withCheckedContinuation { continuation in
            quietWakes.wait(for: count, continuation)?.resume()
        }
    }

    /// Waits until `count` rounds of sending attention have ended, for tests.
    func waitUntilAttentionRounds(_ count: Int) async {
        await withCheckedContinuation { continuation in
            attentionRounds.wait(for: count, continuation)?.resume()
        }
    }

    /// How many tasks wait for this reader's next event, for tests.
    func waitingTasks(of id: UInt64) -> Int {
        waiters[id]?.count ?? 0
    }

    /// Waits until readers' tasks have begun to wait for an event `count` times, for tests.
    func waitUntilReaderWaits(_ count: Int) async {
        await withCheckedContinuation { continuation in
            readerWaits.wait(for: count, continuation)?.resume()
        }
    }

    /// The seam as it stands, for tests.
    var state: SessionSeam<Recognizer> {
        seam
    }
}

// MARK: - Readers

extension SessionService {
    /// A reader the service knows: the subscription that owns it, while it lives, and its number in the seam.
    private struct Registration {
        weak var owner: SessionSubscription<Recognizer>?
        let id: UInt64
    }

    /// The next event for a reader, waiting until there is one; `nil` once its task is cancelled or the service stops.
    func nextEvent(for subscription: SessionSubscription<Recognizer>) async -> SessionEvent? {
        while !Task.isCancelled, !isStopped {
            let id = register(subscription)
            if let event = seam.next(for: id) {
                return event
            }
            await waitForEvents(id)
        }
        // A reader that is cancelled or stopped is let go at once.
        let key = ObjectIdentifier(subscription)
        if let known = registrations.removeValue(forKey: key) {
            seam.unsubscribe(known.id)
        }
        return nil
    }

    /// How many readers the service holds buffers for.
    var readerCount: Int {
        seam.readerCount
    }

    /// The reader's number, made with its opening the first time it asks. A number is never used twice.
    private func register(_ subscription: SessionSubscription<Recognizer>) -> UInt64 {
        let key = ObjectIdentifier(subscription)
        if let known = registrations[key] {
            if known.owner === subscription {
                return known.id
            }
            seam.unsubscribe(known.id)
        }
        let id = nextReader
        nextReader += 1
        registrations[key] = Registration(owner: subscription, id: id)
        seam.subscribe(id)
        return id
    }

    private func waitForEvents(_ id: UInt64) async {
        guard seam.isSubscribed(id), !seam.hasEvent(for: id), !isStopped else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    // Queued beside any other task that waits on the same stream, never in its place.
                    waiters[id, default: []].append(continuation)
                    resume(readerWaits.increment())
                }
            }
        } onCancel: {
            Task { await self.resumeWaiter(id) }
        }
    }

    /// Lets every task that waits for this reader's next event go on; each asks again.
    private func resumeWaiter(_ id: UInt64) {
        for continuation in waiters.removeValue(forKey: id) ?? [] {
            continuation.resume()
        }
    }

    /// Lets go of a reader whose stream is gone, unless its identifier went to a new subscription meanwhile.
    func release(_ key: ObjectIdentifier) {
        guard let known = registrations[key], known.owner == nil else { return }
        registrations[key] = nil
        seam.unsubscribe(known.id)
        resumeWaiter(known.id)
    }
}

/// One reader's place with the service, held by its stream: when the stream goes, so does the reader.
final class SessionSubscription<Recognizer: SessionAgentRecognizer>: Sendable {
    let service: SessionService<Recognizer>

    init(service: SessionService<Recognizer>) {
        self.service = service
    }

    deinit {
        let service = service
        let key = ObjectIdentifier(self)
        Task { await service.release(key) }
    }
}
