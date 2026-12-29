// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
import SightNet

/// Takes the connections the providers report, joins each to who made it, and hands them to the store with the gaps and
/// the minutes that say when Sight was looking (docs/engineering/store.md §15.9).
///
/// It decides nothing itself: `FlowCore` does. This reads the streams, asks the session seam, calls the store and
/// waits, each in a task of its own, so that a slow store holds up neither the reading, while there is room, nor the
/// asking.
///
/// One pipeline serves a provider for as long as that provider object lives, from `start()` to
/// `stop(rebuilding:)`.
public actor FlowPipeline {
    static let log = SightLog(.flows)

    private let sources: [FlowSource]
    private let feed: FlowSessionFeed
    private let sink: any FlowSink
    let clock: FlowClock

    /// What it knows and decides. Tests read it.
    private(set) var core: FlowCore

    /// The tasks that read the streams.
    private var readers: [Task<Void, Never>] = []
    private var asker: Task<Void, Never>?
    private var poller: Task<Void, Never>?
    private var writer: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    /// When the timer fires.
    private var timerDue: Duration?
    /// Readers waiting for room, each to look again.
    private var waitingForRoom: [CheckedContinuation<Void, Never>] = []
    /// Whether an erase or a stop is under way: nothing new is begun meanwhile, and the next one waits its turn.
    private var isClosed = false
    private var waitingForTurn: [CheckedContinuation<Void, Never>] = []
    /// The latest change of the browsers and the agents that was asked for. The next one waits for it. Tests read it.
    private(set) var latestChange: Task<Void, Never>?
    private var isStarted = false
    private var isStopped = false

    /// Makes a pipeline that reads nothing until `start()`. `personUserID` is the person's own account; `browsers` are
    /// the web browsers whose far ends are not stored.
    public init(
        sources: [FlowSource],
        sessions: FlowSessionFeed,
        sink: any FlowSink,
        clock: FlowClock,
        personUserID: UInt32,
        browsers: BrowserList,
        agents: FlowAgents
    ) {
        self.init(sources: sources, sessions: sessions, sink: sink, clock: clock, core: FlowCore(
            sources: sources.map(\.id),
            sessions: sessions.id,
            personUserID: personUserID,
            browsers: browsers,
            agents: agents,
            appStarted: clock.appStarted,
            at: clock.moment
        ))
    }

    /// The same around a core of the test's making.
    init(sources: [FlowSource], sessions: FlowSessionFeed, sink: any FlowSink, clock: FlowClock, core: FlowCore) {
        self.sources = sources
        feed = sessions
        self.sink = sink
        self.clock = clock
        self.core = core
    }

    // MARK: - What the app calls

    /// Starts reading. The store is told of the browsers and asked what the last run left before anything is written.
    public func start() {
        guard !isStarted, !isStopped else { return }
        isStarted = true
        resume()
    }

    /// Stops for good, as when Sight quits: hands over what is held and writes what waits. What a failing store does
    /// not take is lost, and the next start's gap says so.
    ///
    /// With `rebuilding` it then rebuilds the store's files, once, if that is owed for something cleared: as when Sight
    /// is removed and its record kept, so that no start will do it. Without, none is begun, one that is under way is
    /// given up, and the next start pays what is owed. One that is already being written back cannot be given up, and
    /// the last writes wait for it (docs/engineering/store.md §15.8). The answer says how that stands.
    ///
    /// It runs to its end though the caller is cancelled, since a cancelled write stores nothing. It waits for the
    /// store and for each provider and session seam to come back from what they were asked: one that never does hangs
    /// it, so a caller that quits within a time limit goes on without it when that is over.
    @discardableResult
    public func stop(rebuilding: Bool) async -> FlowCompaction {
        await Task { await writeAndClose(rebuilding: rebuilding) }.value
    }

    /// Changes the browsers and the agents, as when the registry is refreshed, the person adds a browser or another app
    /// becomes their default one. What was stored of where a new browser connected is cleared, and nothing more is
    /// written until it is.
    ///
    /// `recognizing` is to change what recognizes the agents. A program may leave one list for the other, and until it
    /// is recognized by the new registry it must not be taken for neither. So while `recognizing` runs, the old list
    /// and the new one are in use together. It always runs, once, and may do nothing when the registry stays.
    ///
    /// Changes are made one at a time, in the order in which they were asked for, and to their end though the caller is
    /// cancelled. So `recognizing` must not ask for another: that one would wait for it.
    public func change(
        to browsers: BrowserList,
        agents: FlowAgents,
        recognizing: @escaping @Sendable () async -> Void
    ) async {
        let before = latestChange
        let turn = Task {
            await before?.value
            use(core.browsers.union(browsers))
            // Before the sessions: one of a new agent is then stored with its name.
            core.use(agents)
            await recognizing()
            use(browsers)
        }
        latestChange = turn
        await turn.value
    }

    private func use(_ browsers: BrowserList) {
        core.use(browsers)
        pump()
    }

    /// Erases what the store has by the work given, and everything held here with it. Nothing from before comes back:
    /// the providers are read again from then on, under a new run, and a connection first seen earlier is passed over.
    /// If the work throws, nothing here is forgotten, and reading goes on as after a stream that ended.
    ///
    /// So the work may throw only if it erased nothing. Were the runs gone and it threw, the store would refuse what
    /// comes after them until the next start. It waits for what `stop(rebuilding:)` waits for.
    public func erase(by work: @Sendable () async throws -> Void) async throws {
        await close()
        defer {
            reopen()
            resume()
        }
        try await work()
        core.erase(at: clock.moment)
    }

    /// Where a connection whose far end is not stored recently went, if it is open or ended in the last ten minutes. It
    /// is held in memory only.
    public func recentFarEnd(of connection: ConnectionID) -> RecentFarEnd? {
        core.settleTail(at: clock.moment)
        return core.tail.farEnd(of: connection)
    }

    // MARK: - Turns

    /// Has what waits written now, and gives the task that writes, if there is one.
    func commitNow() -> Task<Void, Never>? {
        guard isRunning else { return nil }
        core.commitNow(at: clock.moment)
        pump()
        return writer
    }

    /// The work of `stop(rebuilding:)`.
    private func writeAndClose(rebuilding: Bool) async -> FlowCompaction {
        // First of all: a write under way may be waiting for what this ends.
        await sink.prepareToQuit(rebuilding: rebuilding)
        await close()
        defer { reopen() }
        guard !isStopped else { return await sink.compaction }
        isStopped = true
        timer?.cancel()
        core.quit(at: clock.moment)
        await takeSteps()
        core.countUnsettled()
        logCounts()
        return rebuilding ? await sink.compactIfOwed() : await sink.compaction
    }

    /// Waits for an erase or a stop under way, then ends the reading and the writing.
    private func close() async {
        while isClosed {
            await withCheckedContinuation { waitingForTurn.append($0) }
        }
        isClosed = true
        let ending = readers
        readers = []
        ending.forEach { $0.cancel() }
        resumeReaders()
        for reader in ending {
            await reader.value
        }
        for source in sources {
            core.streamEnded(source.id)
        }
        await writer?.value
    }

    private func reopen() {
        isClosed = false
        let waiting = waitingForTurn
        waitingForTurn = []
        waiting.forEach { $0.resume() }
    }

    /// Begins to read, at the start and after an erase.
    private func resume() {
        guard isRunning, readers.isEmpty else { return }
        startReading()
        pump()
    }

    /// Whether something new may be begun.
    var isRunning: Bool {
        isStarted && !isClosed && !isStopped
    }
}

// MARK: - Reading

private extension FlowPipeline {
    func startReading() {
        readers = sources.map { source in Task { await self.read(source) } }
        readers.append(Task { await self.readSessions() })
    }

    /// Reads one provider, and subscribes to it again when its stream ends.
    func read(_ source: FlowSource) async {
        while !Task.isCancelled {
            let capabilities = await source.provider.capabilities()
            guard !Task.isCancelled else { return }
            core.subscribed(to: source.id, capabilities, streamTime: source.streamTime(), at: clock.moment)
            for await event in source.provider.events() {
                await waitForRoom { $0.canRead(source.id) || $0.isGivenUp(source.id) }
                guard !Task.isCancelled, !core.isGivenUp(source.id) else { return }
                core.take(event, from: source.id, at: clock.moment)
                pump()
            }
            guard !Task.isCancelled else { return }
            core.streamEnded(source.id)
            try? await clock.sleep(clock.elapsed() + core.limits.resubscribeAfter)
        }
    }

    func readSessions() async {
        while !Task.isCancelled {
            await waitForRoom { $0.canReadSessions }
            guard !Task.isCancelled else { return }
            core.subscribedToSessions(streamTime: feed.streamTime(), at: clock.moment)
            for await event in feed.sessions.events() {
                await waitForRoom { $0.canReadSessions }
                guard !Task.isCancelled else { return }
                core.take(event, at: clock.moment)
                pump()
            }
            guard !Task.isCancelled else { return }
            try? await clock.sleep(clock.elapsed() + core.limits.resubscribeAfter)
        }
    }

    /// Returns when there is room, or the reader is to end.
    func waitForRoom(_ hasRoom: (FlowCore) -> Bool) async {
        if !hasRoom(core) {
            core.notePause()
        }
        while !hasRoom(core), !Task.isCancelled {
            await withCheckedContinuation { waitingForRoom.append($0) }
        }
    }

    func resumeReaders() {
        let waiting = waitingForRoom
        waitingForRoom = []
        waiting.forEach { $0.resume() }
    }
}

// MARK: - Asking, polling, writing and waiting

private extension FlowPipeline {
    /// Does what is due and starts what has work. Called after every change.
    func pump() {
        guard isRunning else { return }
        core.settle(at: clock.moment)
        if asker == nil, let process = core.takeAsk(at: clock.moment) {
            asker = Task { await self.ask(process) }
        }
        if poller == nil, core.isPollDue {
            let due = core.takePoll()
            poller = Task { await self.poll(due) }
        }
        if writer == nil, core.hasStep {
            writer = Task { await self.write() }
        }
        resumeReaders()
        setTimer()
    }

    /// Asks the session seam about a process, and then about every other that is due.
    func ask(_ first: ProcessKey) async {
        var next: ProcessKey? = first
        while let process = next {
            let answer = await answer(for: process)
            core.take(answer, of: process, at: clock.moment)
            // What it takes back is written now, however long the others take.
            pump()
            next = isRunning ? core.takeAsk(at: clock.moment) : nil
        }
        asker = nil
        pump()
    }

    /// The answer, the records it rests on, and the answer again: news of the process in between makes it no answer.
    func answer(for process: ProcessKey) async -> FlowAnswer {
        let before = await feed.sessions.attribution(of: process)
        guard case .answered = before else { return .notYet }
        let records = await feed.processes.records(along: process)
        let after = await feed.sessions.attribution(of: process)
        return FlowAnswer(before, records, after, of: process)
    }

    /// Asks each provider for its counts. One that does not answer holds up only the others' counts.
    func poll(_ due: [ConnectionProviderID]) async {
        for source in sources where due.contains(source.id) {
            let capabilities = await source.provider.capabilities()
            let status = await source.status()
            core.take(capabilities, status, from: source.id, at: clock.moment)
        }
        poller = nil
        pump()
    }

    func write() async {
        await takeSteps()
        writer = nil
        pump()
    }

    /// Takes the store's steps, one after the other, while there are any. While an erase or a stop waits for the one
    /// under way, no other is begun, but for those of the stop itself.
    func takeSteps() async {
        while isRunning || core.isQuitting, let step = core.nextStep(at: clock.moment) {
            let result = await take(step)
            core.finish(step, result, at: clock.moment)
            if case let .failed(error) = result {
                Self.log.error("The store did not take a step (\(error == .refused, privacy: .public) if refused)")
            }
            resumeReaders()
        }
    }

    func take(_ step: FlowStep) async -> FlowStepResult {
        do throws(FlowSinkError) {
            switch step {
            case let .scrub(browsers):
                try await sink.scrubFarEnds(of: browsers)
            case .readLeftovers:
                return try await .leftovers(sink.leftOpen())
            case let .openRun(_, run):
                return try await .opened(sink.openRun(run))
            case let .write(batch):
                try await sink.write(batch)
            }
            return .done
        } catch {
            return .failed(error)
        }
    }

    /// Sets the timer for what next comes due, unless it already fires no later.
    func setTimer() {
        let due = core.nextDue
        if let timerDue, timerDue <= due {
            return
        }
        timer?.cancel()
        timerDue = due
        timer = Task {
            do {
                try await clock.sleep(due)
            } catch {
                return
            }
            self.timerFired(due)
        }
    }

    func timerFired(_ due: Duration) {
        guard timerDue == due else { return }
        timerDue = nil
        pump()
    }
}
