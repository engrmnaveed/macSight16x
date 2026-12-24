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
    /// The seam, and what the readers' extension shares with the service (`SessionService+Readers.swift`).
    var seam: SessionSeam<Recognizer>

    private var pump: Task<Void, Never>?
    private(set) var quietTask: Task<Void, Never>?
    /// When the stream counts as quiet, on the clock: the quiet time after the latest event or change of file.
    private var quietAt: Duration = .zero
    /// Whether an event or a change of file came since the moment under way was last settled.
    private var settleIsDue = false
    /// Whether the pump waits on the provider's stream: the only time a quiet stream may be settled.
    private(set) var isParked = false
    var isStopped = false
    /// What it has done, counted for tests (`SessionService+Counts.swift`).
    var counters = ServiceCounters()

    private var attentionSent: Attention?
    private var isSendingAttention = false

    var nextReader: UInt64 = 0
    var registrations: [ObjectIdentifier: Registration] = [:]
    /// How many tasks ask for a reader's next event at this moment, by the subscription that owns the reader.
    var tasksAsking: [ObjectIdentifier: Int] = [:]
    /// The tasks that wait for an event, a reader's: more than one only when tasks share its stream, which they should
    /// not; each is let go when an event comes, and all but one wait again.
    var waiters: [UInt64: [CheckedContinuation<Void, Never>]] = [:]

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
        resume(counters.releaseAll())
    }

    /// Changes the recognizer, as when the registry file is refreshed, or the person says what a program is or takes
    /// that back. It applies once the moment under way is settled: at once if the stream stays quiet.
    ///
    /// Call it after every answer and every taking back, without comparing the two recognizers first, as
    /// `AnsweredSessions` does. One whose `fullIdentity` is the same can still know another kind of an agent, and a
    /// call left out loses that. The service finds out by itself whether anything it recognizes changed.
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

    /// The latest records of a process and of those above it, itself first and then each one's parent, as far as the
    /// process table holds them; empty when it does not hold the process. They are read from memory as they stand: it
    /// asks the provider nothing, and waits for no reader.
    ///
    /// They say nothing of who is behind the process. A caller that wants both asks for the answer, the records and the
    /// answer again (`attribution(of:)`), and takes them together only if the two answers are the same. That tells of
    /// news of the process itself, and not of a process above it: one that started before the program above it was
    /// read keeps the answer it had then, though these records show the reading. Working it out again is M2-29's.
    public func records(along process: ProcessKey) -> [ObservedProcess] {
        seam.records(along: process)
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
                park()
                let next = await stream.next()
                isParked = false
                guard let event = next, !isStopped else { break }
                take(event)
                await sendAttention()
            }
            guard !Task.isCancelled, !isStopped else { return }
            // This settles the moment under way, and until the next stream's opening is read there is none to settle.
            seam.beginOpening(after: .sourceFailed)
            settleIsDue = false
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
        resume(counters.taken.increment())
    }

    /// Settles once no event has come for the quiet time: one task, which waits again while events keep coming.
    private func noteActivity() {
        settleIsDue = true
        waitForQuiet()
    }

    /// Notes that the pump is at the provider's stream. If the quiet time passed while it was away with a settle due,
    /// events of the moment may have waited there: the quiet time starts over.
    private func park() {
        isParked = true
        if settleIsDue, clock.elapsed() >= quietAt {
            waitForQuiet()
        }
    }

    /// Starts the quiet time, now, and the task that waits for its end, unless one does.
    private func waitForQuiet() {
        quietAt = clock.elapsed() + timing.quietAfter
        guard quietTask == nil, !isStopped else { return }
        quietTask = Task { await self.settleWhenQuiet() }
    }

    /// Waits until the quiet time has passed, then settles if the pump waits on the provider's stream. While the pump
    /// is away from it (sending attention, or waiting to subscribe again), events of the moment may wait there: this
    /// ends without settling, and the pump starts the quiet time again once it is back (`park()`).
    private func settleWhenQuiet() async {
        while clock.elapsed() < quietAt {
            do {
                try await clock.sleep(until: quietAt)
            } catch {
                quietTask = nil
                return
            }
            guard !isStopped else { return }
            resume(counters.quietWakes.increment())
        }
        quietTask = nil
        guard isParked, settleIsDue else { return }
        settleIsDue = false
        seam.settle()
        resume(counters.settles.increment())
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
        resume(counters.attentionRounds.increment())
    }

    func resume(_ continuations: [CheckedContinuation<Void, Never>]) {
        for continuation in continuations {
            continuation.resume()
        }
    }
}
