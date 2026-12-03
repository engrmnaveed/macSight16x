// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads every vitals source on its schedule and keeps the last hour of what they return.
///
/// Start it with `run()` in a task and stop it by cancelling the task. Everything else can be called at any time,
/// before, during or after a run. How it schedules is in docs/engineering/architecture.md §6.3.
public actor VitalsSampler<SamplerClock: VitalsClock> {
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
    private var attention = VitalsAttention.background
    private var schedule = SamplingSchedule()
    private var history = MetricHistory()
    private var latestSamples: [MetricSourceID: MetricSample] = [:]
    private var pendingMisses: [MetricSourceID: ClosedRange<Int64>] = [:]
    private var subscribers: [Int: AsyncStream<VitalsUpdate>.Continuation] = [:]
    private var nextSubscriber = 0
    private var origin: SamplerClock.Instant?
    private var nap: (task: Task<Void, Never>, until: SamplerClock.Instant)?

    /// Makes a sampler for these sources on this clock. Of two sources with the same identifier, the first is kept.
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
    /// Returns at once if the sampler is already running. After a cancel it returns when the reads in progress end.
    public func run() async {
        guard origin == nil else { return }
        let start = clock.now
        origin = start
        schedule = SamplingSchedule()
        pendingMisses = [:]
        defer {
            origin = nil
            nap = nil
        }

        for (source, capabilities) in await askCapabilities() {
            // From the start, so the first read is at once even if a source took a while to answer.
            apply(capabilities, to: source, at: .zero)
        }

        await withDiscardingTaskGroup { group in
            while !Task.isCancelled {
                let now = start.duration(to: clock.now)
                for step in schedule.steps(at: now) {
                    switch step {
                    case let .read(id, _):
                        guard let source = sources[id] else { continue }
                        let time = clock.date(at: clock.now)
                        group.addTask {
                            let result = await Self.read(source)
                            await self.finish(id, startedAt: time, with: result)
                        }
                    case let .missed(id, from, to, reason):
                        missed(id, from: from, to: to, reason: reason)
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
        schedule.setWatched(attention.watched, at: now)
        wakeIfSooner()
    }

    /// Asks a source again what it can tell, and reads it or stops reading it to match.
    public func refreshCapabilities(of id: MetricSourceID) async {
        guard let source = sources[id] else { return }
        let capabilities = await source.capabilities()
        apply(capabilities, to: id, at: elapsed())
        wakeIfSooner()
    }

    // MARK: - Reading what was recorded

    /// A new stream of everything the sampler records from now on. It ends when the subscriber stops reading it.
    public func updates() -> AsyncStream<VitalsUpdate> {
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
    public func capabilities() -> [MetricSourceID: SourceCapabilities] {
        sourceCapabilities
    }

    /// What a source can tell, as last reported, or `nil` before it has been asked.
    public func capabilities(of id: MetricSourceID) -> SourceCapabilities? {
        sourceCapabilities[id]
    }

    /// The newest sample of a source, or `nil` when it has none.
    public func latestSample(of id: MetricSourceID) -> MetricSample? {
        latestSamples[id]
    }

    /// The newest point of a metric, or `nil` when it has none in the last hour.
    public func latest(of metric: MetricID) -> MetricPoint? {
        history.latest(of: metric)
    }

    /// A metric's points at or after a date, oldest first.
    public func points(of metric: MetricID, since date: Date) -> [MetricPoint] {
        history.points(of: metric, since: date)
    }

    /// A metric's newest points, at most `limit` of them, oldest first.
    public func points(of metric: MetricID, last limit: Int) -> [MetricPoint] {
        history.points(of: metric, last: limit)
    }

    /// A source's gaps that end at or after a date, oldest first.
    public func gaps(of source: MetricSourceID, since date: Date) -> [ObservationGap] {
        history.gaps(of: source, since: date)
    }

    // MARK: - Steps

    private func askCapabilities() async -> [(MetricSourceID, SourceCapabilities)] {
        let found = await withTaskGroup(of: (MetricSourceID, SourceCapabilities).self) { group in
            for id in order {
                guard let source = sources[id] else { continue }
                group.addTask { await (id, source.capabilities()) }
            }
            var found: [MetricSourceID: SourceCapabilities] = [:]
            for await (id, capabilities) in group {
                found[id] = capabilities
            }
            return found
        }
        return order.compactMap { id in found[id].map { (id, $0) } }
    }

    private static func read(_ source: any MetricSource) async -> Result<MetricReadings, SampleFailure> {
        do {
            return try await .success(source.sample())
        } catch {
            return .failure(error)
        }
    }

    private func finish(
        _ id: MetricSourceID,
        startedAt time: Date,
        with result: Result<MetricReadings, SampleFailure>
    ) {
        schedule.finishedReading(id)
        switch result {
        case let .success(readings):
            let sample = MetricSample(source: id, time: time, readings: readings)
            history.record(sample)
            latestSamples[id] = sample
            publish(.sampled(sample))
        case .failure(.readFailed):
            record(ObservationGap(from: time, to: time, reason: .sourceFailed), of: id)
        case let .failure(.unavailable(reason)):
            record(ObservationGap(from: time, to: time, reason: .sourceFailed), of: id)
            apply(.unavailable(reason), to: id, at: elapsed())
        }
        if let slots = pendingMisses.removeValue(forKey: id), let from = date(ofSlot: slots.lowerBound),
           let to = date(ofSlot: slots.upperBound)
        {
            record(ObservationGap(from: from, to: to, reason: .fellBehind), of: id)
        }
    }

    private func missed(_ id: MetricSourceID, from: Int64, to: Int64, reason: GapReason) {
        if reason == .fellBehind {
            // Recorded when the read in progress ends, so the source's updates stay in time order.
            let lower = pendingMisses[id]?.lowerBound ?? from
            pendingMisses[id] = min(lower, from) ... to
        } else if let fromDate = date(ofSlot: from), let toDate = date(ofSlot: to) {
            record(ObservationGap(from: fromDate, to: toDate, reason: reason), of: id)
        }
    }

    private func apply(_ capabilities: SourceCapabilities, to id: MetricSourceID, at now: Duration?) {
        let changed = sourceCapabilities[id] != capabilities
        sourceCapabilities[id] = capabilities
        if let now {
            schedule.set(
                id,
                rule: capabilities.rule,
                isActive: capabilities.isAvailable,
                isWatched: attention.isWatched(id),
                at: now
            )
        }
        if changed {
            publish(.capabilitiesChanged(id, capabilities))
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

    // MARK: - Time

    private func elapsed() -> Duration? {
        origin.map { $0.duration(to: clock.now) }
    }

    private func date(ofSlot slot: Int64) -> Date? {
        origin.map { clock.date(at: $0.advanced(by: .seconds(slot))) }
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

public extension VitalsSampler where SamplerClock == ContinuousClock {
    /// Makes a sampler for these sources on the system's continuous clock, which keeps counting while the Mac sleeps.
    init(sources: [any MetricSource]) {
        self.init(sources: sources, clock: ContinuousClock())
    }
}
