// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals

/// A sampler running on a manual clock, and its updates in the order they came.
struct SamplerRun {
    let clock: ManualClock
    let sampler: VitalsSampler<ManualClock>
    private(set) var task: Task<Void, Never>
    private var updates: AsyncStream<VitalsUpdate>.Iterator

    static func start(
        _ sources: [any MetricSource],
        watched: Set<MetricSourceID> = [],
        clock: ManualClock = ManualClock()
    ) async -> SamplerRun {
        let sampler = VitalsSampler(sources: sources, clock: clock)
        await sampler.setAttention(VitalsAttention(watched: watched))
        let updates = await sampler.updates().makeAsyncIterator()
        let task = Task { await sampler.run() }
        return SamplerRun(clock: clock, sampler: sampler, task: task, updates: updates)
    }

    /// The next updates, in the order they came. Changes of facts are passed over unless asked for: sources with
    /// facts publish one when their facts are first read, which tests about other updates do not care about.
    mutating func next(_ count: Int, includingFacts: Bool = false) async -> [VitalsUpdate] {
        var taken: [VitalsUpdate] = []
        while taken.count < count, let update = await updates.next() {
            if case .factsChanged = update, !includingFacts {
                continue
            }
            taken.append(update)
        }
        return taken
    }

    /// What a stand-in source's read looks like when it began at this many seconds.
    func sampled(_ source: MetricSourceID, at seconds: Double, value: Double) -> VitalsUpdate {
        .sampled(MetricSample(source: source, time: clock.date(seconds), readings: [StandIn.metric: .known(value)]))
    }

    /// At an exact slot boundary the failed read has ended but its gap has no length yet.
    func untilFailed(_ id: MetricSourceID, at second: Double) async {
        while !Task.isCancelled, await sampler.failedThrough[id] != .seconds(second) {
            await Task.yield()
        }
    }

    /// Stops the run and waits until it has ended.
    func stop() async {
        task.cancel()
        await task.value
    }

    /// Cancels the run and starts another at once, without waiting for the first to end.
    mutating func restartAtOnce() {
        task.cancel()
        let sampler = sampler
        task = Task { await sampler.run() }
    }

    /// Starts a run after the previous one was stopped.
    mutating func start() {
        let sampler = sampler
        task = Task { await sampler.run() }
    }
}
