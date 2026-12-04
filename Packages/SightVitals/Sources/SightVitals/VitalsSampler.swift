// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads every vitals source on its schedule and keeps the last hour of what they return.
///
/// Start it with `run()` in a task and stop it by cancelling the task. Everything else can be called at any time,
/// before, during or after a run. How it schedules is in docs/engineering/architecture.md §6.3.
public actor VitalsSampler<SamplerClock: VitalsClock>: VitalsProvider {
    /// How many updates a subscriber can fall behind before it loses the oldest of them.
    public static var updateBufferLimit: Int {
        1024
    }

    /// How late a wakeup may come, so the system can group it with others.
    private static var wakeTolerance: Duration {
        .milliseconds(100)
    }

    /// How long to sleep when no source is due at all.
    private static var idleWait: Duration {
        .seconds(3600)
    }

    private let clock: SamplerClock
    private let sources: [MetricSourceID: any MetricSource]
    private let order: [MetricSourceID]

    private var sourceCapabilities: [MetricSourceID: SourceCapabilities] = [:]
    /// Each request for capabilities is numbered, so an older answer never replaces a newer one.
    private var asks = 0
    private var appliedAsk: [MetricSourceID: Int] = [:]
    private var attention = VitalsAttention.background
    private var schedule = SamplingSchedule()
    private var history = MetricHistory()
    private var latestSamples: [MetricSourceID: MetricSample] = [:]
    /// The slots each source skipped while its read ran: from the start of the first to the end of the last.
    private var pendingMisses: [MetricSourceID: (from: Int64, until: Int64)] = [:]
    private var subscribers: [Int: AsyncStream<VitalsUpdate>.Continuation] = [:]
    private var nextSubscriber = 0

    private var isRunning = false
    private var runWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextRunWaiter = 0
    private var origin: SamplerClock.Instant?
    private var nap: (task: Task<Void, Never>, until: SamplerClock.Instant)?

    /// Makes a sampler for these sources on this clock. Of two sources with the same identifier, the first is kept and
    /// the second is never read.
    public init(sources: [any MetricSource], clock: SamplerClock) {
        var byID: [MetricSourceID: any MetricSource] = [:]
        var order: [MetricSourceID] = []
        for source in sources where byID[source.id] == nil {
            byID[source.id] = source
            order.append(source.id)
        }
        self.sources = byID
        self.order = order
        self.clock = clock
    }

    // MARK: - Running

    /// Asks every source for its capabilities, then reads them on schedule until the task is cancelled.
    ///
    /// One run at a time: a run started while another is still running waits for it to end, so stopping and starting
    /// again at once works. After a cancel, a run returns when the reads in progress have returned.
    public func run() async {
        guard await takeOverRunning() else { return }
        defer { endRunning() }
        let start = clock.now
        recordRestart(at: clock.date(at: start))
        origin = start
        schedule = SamplingSchedule()
        pendingMisses = [:]

        for answer in await askCapabilities() {
            // From the start, so the first read is at once even if a source took a while to answer.
            apply(answer.capabilities, to: answer.source, ask: answer.ask, at: .zero)
        }

        await withDiscardingTaskGroup { group in
            while !Task.isCancelled {
                let now = start.duration(to: clock.now)
                for step in schedule.steps(at: now) {
                    switch step {
                    case let .read(id, slot):
                        guard let source = sources[id] else { continue }
                        // The slot ends where the next one starts, at the interval in force now. A source that is
                        // read always has an interval; the grid's one second stands in, so no gap can be empty.
                        let slotEnd = slot + (schedule.interval(of: id) ?? 1)
                        let continuity = schedule.continuity(of: id)
                        let context = SampleContext(
                            time: clock.date(at: clock.now),
                            sincePrevious: continuity?.sincePrevious,
                            isContinuous: continuity?.isContinuous ?? false
                        )
                        group.addTask {
                            let result = await Self.read(source, context)
                            await self.finish(id, slot: slot ..< slotEnd, startedAt: context.time, with: result)
                        }
                    case let .missed(id, from, until, reason):
                        missed(id, from: from, until: until, reason: reason)
                    }
                }
                let wake = schedule.nextWake().map { start.advanced(by: .seconds($0)) }
                await sleep(until: wake ?? clock.now.advanced(by: Self.idleWait))
            }
        }
    }

    /// Says which sources someone is looking at. A watched source is read more often from now on.
    public func setAttention(_ attention: VitalsAttention) {
        self.attention = attention
        guard let now = elapsed() else { return }
        for source in schedule.setWatched(attention.watched, at: now) {
            history.closeGap(of: source)
        }
        wakeIfSooner()
    }

    /// Asks a source again what it can tell, and reads it or stops reading it to match.
    public func refreshCapabilities(of id: MetricSourceID) async {
        guard let source = sources[id] else { return }
        let ask = nextAsk()
        let capabilities = await source.capabilities()
        apply(capabilities, to: id, ask: ask, at: elapsed())
        wakeIfSooner()
    }

    // MARK: - Steps

    /// A source's answer to a numbered request for its capabilities.
    private struct Answer {
        let source: MetricSourceID
        let ask: Int
        let capabilities: SourceCapabilities
    }

    private func askCapabilities() async -> [Answer] {
        let asked = order.compactMap { id in sources[id].map { (id, nextAsk(), $0) } }
        let found = await withTaskGroup(of: (MetricSourceID, SourceCapabilities).self) { group in
            for (id, _, source) in asked {
                group.addTask { await (id, source.capabilities()) }
            }
            var found: [MetricSourceID: SourceCapabilities] = [:]
            for await (id, capabilities) in group {
                found[id] = capabilities
            }
            return found
        }
        return asked.compactMap { id, ask, _ in found[id].map { Answer(source: id, ask: ask, capabilities: $0) } }
    }

    private static func read(
        _ source: any MetricSource,
        _ context: SampleContext
    ) async -> Result<MetricReadings, SampleFailure> {
        do {
            return try await .success(source.sample(context: context))
        } catch {
            return .failure(error)
        }
    }

    /// Records what a read returned. A read that failed is a gap as long as its slot, `slot`, in seconds since the
    /// run started: a gap covers the slots it stands for, so it is never of zero length.
    private func finish(
        _ id: MetricSourceID,
        slot: Range<Int64>,
        startedAt time: Date,
        with result: Result<MetricReadings, SampleFailure>
    ) {
        switch result {
        case let .success(readings):
            schedule.finishedReading(id, succeeded: true)
            let sample = MetricSample(source: id, time: time, readings: readings)
            history.record(sample)
            latestSamples[id] = sample
            publish(.sampled(sample))
        case .failure(.readFailed):
            schedule.finishedReading(id, succeeded: false)
            recordGap(of: id, from: slot.lowerBound, until: slot.upperBound, reason: .sourceFailed)
        case let .failure(.unavailable(reason)):
            schedule.finishedReading(id, succeeded: false)
            recordGap(of: id, from: slot.lowerBound, until: slot.upperBound, reason: .sourceFailed)
            apply(.unavailable(reason), to: id, ask: nextAsk(), at: elapsed())
        }
        if let skipped = pendingMisses.removeValue(forKey: id) {
            recordGap(of: id, from: skipped.from, until: skipped.until, reason: .fellBehind)
        }
    }

    /// Takes note of slots that passed without a read. They end at `until`, the start of the slot after the last.
    private func missed(_ id: MetricSourceID, from: Int64, until: Int64, reason: GapReason) {
        if reason == .fellBehind {
            // Recorded when the read in progress ends, so the source's updates stay in time order.
            let earlier = pendingMisses[id]
            pendingMisses[id] = (min(earlier?.from ?? from, from), max(earlier?.until ?? until, until))
        } else {
            recordGap(of: id, from: from, until: until, reason: reason)
        }
    }

    /// Records the gap that slots without a reading stand for: from the start of the first to the start of the slot
    /// after the last, both in seconds since the run started.
    private func recordGap(of id: MetricSourceID, from: Int64, until: Int64, reason: GapReason) {
        guard let fromDate = date(ofSlot: from), let toDate = date(ofSlot: until) else { return }
        record(ObservationGap(from: fromDate, to: toDate, reason: reason), of: id)
    }

    /// Takes a source's capabilities, unless a newer request has already been answered, and reads it or stops reading
    /// it to match.
    private func apply(_ capabilities: SourceCapabilities, to id: MetricSourceID, ask: Int, at now: Duration?) {
        guard ask > appliedAsk[id] ?? 0 else { return }
        appliedAsk[id] = ask
        let changed = sourceCapabilities[id] != capabilities
        sourceCapabilities[id] = capabilities
        if !capabilities.isAvailable {
            latestSamples[id] = nil
        }
        if let now {
            let stopped = schedule.set(
                id,
                rule: capabilities.rule,
                isActive: capabilities.isAvailable,
                isWatched: attention.isWatched(id),
                at: now
            )
            if stopped {
                history.closeGap(of: id)
            }
        }
        if changed {
            publish(.capabilitiesChanged(id, capabilities))
        }
    }

    /// Records that the sampler was not running between each source's last sample and now, for the sources it was
    /// reading when the previous run stopped.
    private func recordRestart(at restart: Date) {
        for id in order where schedule.isScheduled(id) {
            guard let last = latestSamples[id], last.time < restart else { continue }
            record(ObservationGap(from: last.time, to: restart, reason: .notRunning), of: id)
        }
    }

    private func record(_ gap: ObservationGap, of id: MetricSourceID) {
        history.record(gap, of: id)
        publish(.missed(id, gap))
    }

    private func publish(_ update: VitalsUpdate) {
        for continuation in subscribers.values {
            continuation.yield(update)
        }
    }

    private func unsubscribe(_ key: Int) {
        subscribers[key] = nil
    }

    private func nextAsk() -> Int {
        asks += 1
        return asks
    }
}

/// Running one at a time, and time.
extension VitalsSampler {
    // MARK: - One run at a time

    /// Waits until no other run is running, then marks this one as running. False if the task was cancelled first.
    private func takeOverRunning() async -> Bool {
        while isRunning {
            if Task.isCancelled {
                return false
            }
            let key = nextRunWaiter
            nextRunWaiter += 1
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    runWaiters[key] = continuation
                }
            } onCancel: {
                Task { await self.stopWaiting(key) }
            }
        }
        if Task.isCancelled {
            return false
        }
        isRunning = true
        return true
    }

    private func stopWaiting(_ key: Int) {
        runWaiters.removeValue(forKey: key)?.resume()
    }

    private func endRunning() {
        isRunning = false
        origin = nil
        nap = nil
        let waiting = runWaiters.values
        runWaiters = [:]
        for continuation in waiting {
            continuation.resume()
        }
    }

    // MARK: - Time

    private func elapsed() -> Duration? {
        origin.map { $0.duration(to: clock.now) }
    }

    private func date(ofSlot slot: Int64) -> Date? {
        origin.map { clock.date(at: $0.advanced(by: .seconds(slot))) }
    }

    /// Points at or before this date are more than an hour old.
    private func historyCutoff() -> Date {
        clock.date(at: clock.now).addingTimeInterval(-MetricHistory.span)
    }

    /// Sleeps until a deadline, or until `wakeIfSooner` finds something due before it.
    private func sleep(until deadline: SamplerClock.Instant) async {
        let clock = clock
        let task = Task<Void, Never> {
            try? await clock.sleep(until: deadline, tolerance: Self.wakeTolerance)
        }
        nap = (task, deadline)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        nap = nil
    }

    private func wakeIfSooner() {
        guard let origin, let nap, let next = schedule.nextWake() else { return }
        if origin.advanced(by: .seconds(next)) < nap.until {
            nap.task.cancel()
        }
    }
}

/// The parts of `VitalsProvider` that read what was recorded.
public extension VitalsSampler {
    /// A new stream of everything the sampler records from now on. It ends when the subscriber stops reading it.
    func updates() -> AsyncStream<VitalsUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: VitalsUpdate.self,
            bufferingPolicy: .bufferingNewest(Self.updateBufferLimit)
        )
        let key = nextSubscriber
        nextSubscriber += 1
        subscribers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribe(key) }
        }
        return stream
    }

    /// What each source can tell, as last reported.
    func capabilities() -> [MetricSourceID: SourceCapabilities] {
        sourceCapabilities
    }

    /// The newest sample of a source in the last hour, or `nil` when it has none or is unavailable.
    func latestSample(of id: MetricSourceID) -> MetricSample? {
        latestSamples[id].flatMap { $0.time > historyCutoff() ? $0 : nil }
    }

    /// The metrics of a source that have points in the last hour, whether or not they still appear in its samples.
    func metrics(of id: MetricSourceID) -> Set<MetricID> {
        history.metrics(of: id, after: historyCutoff())
    }

    /// The newest point of a metric in the last hour, or `nil` when it has none.
    func latest(of metric: MetricID) -> MetricPoint? {
        history.latest(of: metric, after: historyCutoff())
    }

    /// A metric's points at or after a date and in the last hour, oldest first.
    func points(of metric: MetricID, since date: Date) -> [MetricPoint] {
        history.points(of: metric, since: date, after: historyCutoff())
    }

    /// A metric's newest points in the last hour, at most `limit` of them, oldest first.
    func points(of metric: MetricID, last limit: Int) -> [MetricPoint] {
        history.points(of: metric, last: limit, after: historyCutoff())
    }

    /// A source's gaps that end at or after a date and in the last hour, oldest first.
    func gaps(of source: MetricSourceID, since date: Date) -> [ObservationGap] {
        history.gaps(of: source, since: date, after: historyCutoff())
    }
}

public extension VitalsSampler where SamplerClock == ContinuousClock {
    /// Makes a sampler for these sources on the system's continuous clock, which keeps counting while the Mac sleeps.
    init(sources: [any MetricSource]) {
        self.init(sources: sources, clock: ContinuousClock())
    }
}
