// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The app's source of agent sessions: an actor that owns the subscription to the process provider, the process table,
/// the attribution memory and the session engine, and serves the seam to every reader (`SessionSource`;
/// actors-and-agents §4, "The seam").
///
/// - **The subscription.** It reads the provider's stream from its opening on. When that stream ends, it waits
///   `SessionServiceTiming.resubscribeAfter` on its clock, subscribes again and tells the engine so
///   (`SessionEngine.beginOpening(after:)`, with the reason `sourceFailed`): the new opening is read as a resync after
///   a gap, and readers are given that gap.
/// - **Settling.** The engine works a moment out when the next moment begins. When no event has come for
///   `SessionServiceTiming.quietAfter` on its clock, the stream has gone quiet, and it settles the moment under way, so
///   that what it changed is published without waiting for the next look; after a change of registry file too, which
///   applies only once the moment is settled. A settle while an event of that moment could still come is counted
///   (`SessionCounts.eventsAfterSettle`).
/// - **Attention.** It asks the provider to watch the agent processes of the sessions going on, combined with whether
///   a screen is watching (`setWatched(_:)`), so that the fork watch catches the short-lived children they start. It
///   sends a new attention only when it changes, one at a time, in order. The attention holds process keys only.
/// - **Readers.** Each call to `events()` is a new reader, which joins when it first asks: its opening is every session
///   kept now, and it gets no history. A reader whose task is cancelled is let go at once; one that stops asking falls
///   behind at `ProviderStream.bufferLimit` events, and costs nothing more.
public actor SessionService<Recognizer: SessionAgentRecognizer>: SessionSource {
    private let provider: any ProcessProvider
    private let clock: ServiceClock
    private let timing: SessionServiceTiming
    private var seam: SessionSeam<Recognizer>

    private var pump: Task<Void, Never>?
    private var quietTask: Task<Void, Never>?
    /// When the stream counts as quiet, on the clock: the quiet time after the latest event or change of file.
    private var quietAt: Duration = .zero
    private var isStopped = false
    /// Events taken from the provider, and quiet settles made, for tests.
    private(set) var eventsTaken = 0
    private(set) var quietSettles = 0
    private var takenWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var settleWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    private var attentionSent: Attention?
    private var isSendingAttention = false

    private var nextReader: UInt64 = 0
    private var registrations: [ObjectIdentifier: Registration] = [:]
    private var waiters: [UInt64: CheckedContinuation<Void, Never>] = [:]

    /// Starts a service over `provider`: reads its capabilities, makes the engine and subscribes.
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

    /// Stops reading the provider. Every reader's stream ends.
    public func stop() {
        isStopped = true
        pump?.cancel()
        quietTask?.cancel()
        pump = nil
        quietTask = nil
        for id in Array(waiters.keys) {
            resumeWaiter(id)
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

    /// Reads the provider's stream, and subscribes again whenever it ends, until stopped.
    private func read() async {
        var first = true
        while !Task.isCancelled, !isStopped {
            if !first {
                do {
                    try await clock.sleep(until: clock.elapsed() + timing.resubscribeAfter)
                } catch {
                    return
                }
                guard !Task.isCancelled, !isStopped else { return }
                seam.beginOpening(after: .sourceFailed)
                afterChange()
            }
            first = false
            for await event in provider.events() {
                guard !isStopped else { return }
                take(event)
                await sendAttention()
            }
        }
    }

    private func take(_ event: ProcessEvent) {
        seam.apply(event)
        eventsTaken += 1
        afterChange()
        noteActivity()
        let reached = takenWaiters.filter { $0.count <= eventsTaken }
        takenWaiters.removeAll { $0.count <= eventsTaken }
        for waiter in reached {
            waiter.continuation.resume()
        }
    }

    /// Settles once no event has come for the quiet time: one task, which waits again while events keep coming.
    private func noteActivity() {
        quietAt = clock.elapsed() + timing.quietAfter
        guard quietTask == nil, !isStopped else { return }
        quietTask = Task { await self.settleWhenQuiet() }
    }

    private func settleWhenQuiet() async {
        while clock.elapsed() < quietAt {
            do {
                try await clock.sleep(until: quietAt)
            } catch {
                quietTask = nil
                return
            }
            guard !isStopped else { return }
        }
        quietTask = nil
        seam.settle()
        quietSettles += 1
        let reached = settleWaiters.filter { $0.count <= quietSettles }
        settleWaiters.removeAll { $0.count <= quietSettles }
        for waiter in reached {
            waiter.continuation.resume()
        }
        afterChange()
        await sendAttention()
    }

    /// Lets readers with an event go on.
    private func afterChange() {
        for id in Array(waiters.keys) where seam.hasEvent(for: id) {
            resumeWaiter(id)
        }
    }

    /// Sends the provider the attention the seam asks for, if it changed: one at a time, the latest last.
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
    }

    /// Waits until the service has taken `count` events from the provider, for tests.
    func waitUntilTaken(_ count: Int) async {
        guard eventsTaken < count else { return }
        await withCheckedContinuation { continuation in
            takenWaiters.append((count, continuation))
        }
    }

    /// Waits until the service has settled a quiet stream `count` times, for tests.
    func waitUntilQuietSettles(_ count: Int) async {
        guard quietSettles < count else { return }
        await withCheckedContinuation { continuation in
            settleWaiters.append((count, continuation))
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
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.resumeWaiter(id) }
        }
    }

    private func resumeWaiter(_ id: UInt64) {
        waiters.removeValue(forKey: id)?.resume()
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
