// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// Keeps vitals history beyond the sampler's hour, and reads it back for the charts.
///
/// The store is the single writer of the vitals tables. Once a minute it reads the hour the sampler holds, writes the
/// minutes that have closed in one transaction, then runs whichever of its jobs is due: sealing recent minutes, adding
/// a finished day to the coarse tiers, and deleting what is past its retention. Reads never wait for a write: each
/// takes its own snapshot. How it all works is in docs/engineering/store.md.
public actor MetricsStore {
    static let log = SightLog(.store)

    /// The most series the store keeps at once. A metric beyond it is not stored, and the refusal is counted.
    public static let seriesLimit = 5000

    /// How long after a minute closes the store reads it. A reading that arrives later is still taken at the next
    /// pull, which reads the previous minute again.
    public static let pullDelay: TimeInterval = 10

    /// How long a pull of `run` waits for the database's writer in all before it is given up. It leaves what is done
    /// after the pull its time before the next one is due.
    static let writerWait = Duration.seconds(10)

    /// How long the loop of `run` waits for what is done after a pull. With both waits run out, the next pull is still
    /// the next minute's.
    static let workWait = Duration.seconds(15)

    /// How far back the sampler's rings reach, less a minute: the oldest minute the store can still read whole.
    static let ringReach: Int64 = 3600 - 60

    /// The database the store writes to.
    public nonisolated let database: SightDatabase
    nonisolated let retention: StoreRetention
    let clock: any StoreClock
    /// Tells this store's steps of the clock from those of another over the same database.
    let stepper = UUID()

    var progress: StoreProgress?
    var memory = IntakeMemory()
    var previousReading: ClockReading?
    /// The wall-clock time before which no point and no gap is taken from the sampler. Two things set it in a run:
    /// - The pull at which the skew last changed. The sampler stamps each reading with the wall clock when it is taken,
    ///   and its ring drops readings stamped after a newer one, so everything it stamped before the change is earlier
    ///   than this and nothing after is. Moved by the new skew, those would land at the wrong time.
    /// - The last erase. What the sampler holds from before it was erased.
    ///
    /// Where the wall clock is found set back to before this, it moves back with it. Nothing would be taken otherwise
    /// until the clock came there again, which may be a month.
    var continuityFrom: Date?
    /// Whether a pull or an erase of this run set how far the store got. Until one did, the time from there to the
    /// first reading is time in which Sight did not run.
    var isCursorOfThisRun = false
    /// Whether a pull is under way.
    private var isPulling = false
    var deleting = false
    var afterPull: CheckedContinuation<Void, Never>?
    var seriesIDs: [MetricID: Int64] = [:]
    /// Metrics refused since launch because of `seriesLimit`.
    private(set) var refusedMetrics: Set<MetricID> = []

    /// Makes a store over an open database.
    public init(
        database: SightDatabase,
        retention: StoreRetention = .standard,
        clock: any StoreClock = SystemStoreClock()
    ) {
        self.database = database
        self.retention = retention
        self.clock = clock
    }

    /// Opens the database at a file URL and makes a store over it.
    public static func open(
        at url: URL,
        retention: StoreRetention = .standard,
        clock: any StoreClock = SystemStoreClock()
    ) async throws(StoreError) -> MetricsStore {
        try await MetricsStore(database: SightDatabase.open(at: url), retention: retention, clock: clock)
    }

    // MARK: - Running

    /// Pulls once a minute, a little after each minute closes, until the task is cancelled. The wait has leeway, so
    /// the system can join the wakeup to another one; there is at most one wakeup a minute.
    ///
    /// `work` is what else is done once a minute: it is called when each pull is over, also one that failed, and the
    /// next pull waits for it, for `workWait` at the most. So it runs beside no pull, unless it takes longer than that.
    /// It is then left to go on, beside the pulls and the next minute's call. So each thing in it needs a limit of its
    /// own, or does nothing while it is already under way. Once the task is cancelled it is not called any more, and
    /// what still goes on is cancelled and waited for.
    ///
    /// Something else can hold the database's writer for minutes, and `work` is called all the same: a pull gives up
    /// when it has waited for the writer for `writerWait`. The sampler keeps an hour, so the next one takes its minute.
    public func run(
        reading provider: any VitalsProvider,
        afterEachPull work: @escaping @Sendable () async -> Void = {}
    ) async {
        await run(reading: provider, limitsOn: ContinuousClock(), afterEachPull: work) { delay in
            try await Task.sleep(for: .milliseconds(Int64(delay * 1000)), tolerance: .seconds(5))
        }
    }

    /// The same, with its limits on a clock of the caller's, and waiting between two pulls as the caller says.
    func run(
        reading provider: any VitalsProvider,
        limitsOn limits: any Clock<Duration>,
        afterEachPull work: @escaping @Sendable () async -> Void,
        waiting wait: @Sendable (_ seconds: TimeInterval) async throws -> Void
    ) async {
        await withDiscardingTaskGroup { group in
            while !Task.isCancelled {
                do {
                    try await pull(from: provider, within: WriterWait(Self.writerWait, on: limits))
                } catch {
                    Self.log.error("A pull did not complete; the next one tries again")
                }
                guard !Task.isCancelled else { return }
                let (ends, end) = AsyncStream<Void>.makeStream()
                group.addTask {
                    await work()
                    end.finish()
                }
                let limited = Task {
                    guard await (try? limits.sleep(for: Self.workWait)) != nil else { return }
                    Self.log.notice("What is done after a pull goes on past its time; the pulls go on without it")
                    end.finish()
                }
                for await _ in ends {}
                limited.cancel()
                try? await wait(Self.delayToNextPull(after: clock.now().wall))
            }
        }
    }

    /// The wait until `pullDelay` seconds after the next minute closes, at least half a minute.
    static func delayToNextPull(after date: Date) -> TimeInterval {
        let seconds = date.timeIntervalSince1970
        let delay = (seconds / 60).rounded(.down) * 60 + 60 + pullDelay - seconds
        return delay < 30 ? delay + 60 : delay
    }

    /// Takes every minute that has closed since the last pull from the sampler, writes it, and runs the jobs that are
    /// due. A pull that fails writes nothing; the next one takes the same minutes. While one is under way another does
    /// nothing, and what has closed since is the next one's. It waits for the database's writer as long as it takes.
    public func pull(from provider: any VitalsProvider) async throws(StoreError) {
        try await pull(from: provider, within: nil)
    }

    /// The same, waiting for the writer no longer than a wait allows, if one is given. A pull that is given up has
    /// failed: it writes nothing then or later. One that is given up at a job has written its minutes.
    func pull(from provider: any VitalsProvider, within wait: WriterWait?) async throws(StoreError) {
        guard !isPulling, !deleting else { return }
        isPulling = true
        defer {
            isPulling = false
            afterPull.take()?.resume()
        }
        let now = clock.now()
        let stored = try await loadedProgress()
        let step = try await stepClock(stored, now: now)
        if step.settling {
            try await settle(stored, clock: step.state, within: wait)
            return
        }
        let time = Date(timeIntervalSince1970: step.storeTime)
        let closedThrough = minuteStart(time)
        var next = stored
        next.clock = step.state
        let movedBack = stored.pulledThrough.map { closedThrough < $0 - 60 } ?? false
        if movedBack {
            next.restart(at: closedThrough)
        }
        let fresh = previousReading == nil || step.jumped || movedBack
        var memory = fresh ? IntakeMemory() : memory

        let window = intakeWindow(stored: next.pulledThrough, closedThrough: closedThrough, fresh: fresh)
        let fetches = await fetch(from: provider, since: window.start, time: time, skew: step.state.skew)
        var batch = IntakeCollector.collect(fetches, window: window, memory: &memory, now: time)
        batch.gaps += storeGaps(stored: next.pulledThrough, window: window, fetches: fetches, now: time)
        next.pulledThrough = max(next.pulledThrough ?? closedThrough, closedThrough)

        let written = try await write(batch, from: stored, to: next, within: wait)
        guard reached(written == nil ? nil : next, from: stored), let written else { return }
        self.memory = memory
        previousReading = now
        isCursorOfThisRun = true
        seriesIDs.merge(written.added) { $1 }
        if !written.refused.isEmpty {
            refusedMetrics.formUnion(written.refused)
            let refused = refusedMetrics.count
            let limit = Self.seriesLimit
            Self.log.notice("\(refused, privacy: .public) metrics refused: at most \(limit, privacy: .public) series")
        }
        try await runJobs(at: time, within: wait)
    }

    /// Records only the clocks, in the first minutes after a start, while store time may still follow a correction
    /// of the wall clock. The next pull after them reads the sampler's hour afresh.
    private func settle(
        _ stored: StoreProgress,
        clock state: ClockState,
        within wait: WriterWait?
    ) async throws(StoreError) {
        var next = stored
        next.clock = state
        guard try await transaction("clock", from: stored, to: next, within: wait, { _ in }) else { return }
        previousReading = nil
        memory = IntakeMemory()
    }

    /// Closes the database, and says whether it is closed (`SightDatabase.close()`). Everything after this fails.
    @discardableResult
    public func close() -> Bool {
        database.close()
    }

    // MARK: - Pull steps

    func pausePulls() async {
        deleting = true
        if isPulling {
            await withCheckedContinuation { afterPull = $0 }
        }
    }

    func resumePulls() {
        deleting = false
    }

    func erased(_ saved: StoreProgress, at wall: Date) {
        startAfresh(from: saved)
        refusedMetrics.removeAll()
        continuityFrom = max(continuityFrom ?? wall, wall)
        isCursorOfThisRun = true
    }

    /// Where the store stands, which the caller's `load` reads from its row where nothing has yet.
    func loadedProgress(
        _ load: @escaping @Sendable (Database) throws -> StoreProgress = StoreProgress.load
    ) async throws(StoreError) -> StoreProgress {
        if let progress {
            return progress
        }
        guard !database.isClosed else { throw .closed }
        do {
            let loaded = try await database.pool.read(load)
            progress = loaded
            return loaded
        } catch {
            throw .writeFailed
        }
    }

    /// Takes in how a transaction that went out from `stored` ended: with `next` written, or with nothing (`nil`), as
    /// the row no longer said that. Returns whether the store goes on from `next`. It does not where an erase was over
    /// before this: that has set where the store stands.
    func reached(_ next: StoreProgress?, from stored: StoreProgress) -> Bool {
        guard progress == stored else { return false }
        guard let next else {
            startAfresh(from: nil)
            return false
        }
        progress = next
        return true
    }

    /// Forgets what the store knew of its rows. It goes on from a progress, or reads it again where that is `nil`.
    func startAfresh(from progress: StoreProgress?) {
        self.progress = progress
        memory = IntakeMemory()
        previousReading = nil
        seriesIDs = [:]
    }

    /// The minutes to take, in store time: from the last pull's, less a minute to catch late readings, to the minute in
    /// progress. Nothing before the newest minute already written is ever written again except that one minute, so a
    /// row is only replaced by a newer reading of the same minute. After a launch or a jump of the wall clock nothing
    /// is read again, since points from before it may not line up.
    private func intakeWindow(stored: Int64?, closedThrough: Int64, fresh: Bool) -> IntakeWindow {
        let ringStart = closedThrough - Self.ringReach
        guard let stored else {
            return IntakeWindow(start: ringStart, lookBackEnd: ringStart, end: closedThrough)
        }
        if fresh || stored < ringStart {
            let start = max(stored, ringStart)
            return IntakeWindow(start: start, lookBackEnd: start, end: closedThrough)
        }
        return IntakeWindow(start: stored - 60, lookBackEnd: stored, end: closedThrough)
    }

    /// Reads each source's points and gaps from the sampler, moved from the wall clock to store time by `skew`, and
    /// none stamped before the skew last changed or the vitals were last erased (`continuityFrom`).
    private func fetch(
        from provider: any VitalsProvider,
        since start: Int64,
        time: Date,
        skew: TimeInterval
    ) async -> [SourceFetch] {
        let floor = continuityFrom ?? .distantPast
        let since = max(Date(timeIntervalSince1970: TimeInterval(start) + skew), floor)
        var fetches: [SourceFetch] = []
        for (source, capabilities) in await provider.capabilities().sorted(by: { $0.key.text < $1.key.text }) {
            let rule = capabilities.rule
            let slowest = (rule.otherwise ?? rule.whileWatched).timeInterval
            var points: [MetricID: [MetricPoint]] = [:]
            for metric in await provider.metrics(of: source) {
                let found = await provider.points(of: metric, since: since)
                if !found.isEmpty {
                    points[metric] = skew == 0 ? found : found.map {
                        MetricPoint(time: $0.time.addingTimeInterval(-skew), value: $0.value)
                    }
                }
            }
            // A gap that ends before the floor has nothing left after it and is not taken.
            let gaps = await provider.gaps(of: source, since: max(time.addingTimeInterval(skew - 3600), floor))
                .compactMap {
                    ObservationGap(
                        from: max($0.from, floor).addingTimeInterval(-skew),
                        to: $0.to.addingTimeInterval(-skew),
                        reason: $0.reason
                    )
                }
            fetches.append(SourceFetch(source: source, slowestInterval: slowest, points: points, gaps: gaps))
        }
        return fetches
    }

    /// Gaps only the store can know: the time since the last launch's last minute, and minutes the store could not
    /// write while the sampler still held them.
    private func storeGaps(stored: Int64?, window: IntakeWindow, fetches: [SourceFetch], now: Date) -> [SourceGap] {
        guard let stored else { return [] }
        let from = Date(timeIntervalSince1970: TimeInterval(stored))
        if !isCursorOfThisRun {
            return fetches.compactMap { fetch in
                let first = fetch.points.values.compactMap(\.first?.time).min() ?? now
                guard first > from else { return nil }
                return ObservationGap(from: from, to: first, reason: .notRunning)
                    .map { SourceGap(source: fetch.source, gap: $0) }
            }
        }
        guard stored < window.start,
              let gap = ObservationGap(
                  from: from,
                  to: Date(timeIntervalSince1970: TimeInterval(window.start)),
                  reason: .fellBehind
              ) else { return [] }
        return fetches.map { SourceGap(source: $0.source, gap: gap) }
    }
}

extension Duration {
    /// The duration in seconds.
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
