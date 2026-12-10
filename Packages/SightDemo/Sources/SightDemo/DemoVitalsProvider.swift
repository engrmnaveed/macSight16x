// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The copy guide's sample vitals: a fixed hour that ends at the sample day's "now", 10:02, played on a clock the
/// caller moves.
///
/// Every read answers from the clock's time, as the sampler answers from the Mac's: the reads of the hour the clock
/// has reached that are less than an hour old. Before the clock reaches the hour nothing has been read; at 10:02 the
/// whole hour is there; past 10:02 nothing new is read and the hour slides away. What each source can tell, and its
/// facts, are the same at every time. Demo mode covers what the live sources cover on the Mac the guide describes,
/// and nothing more. It runs no sampler and reads nothing of the Mac it runs on.
public struct DemoVitalsProvider: VitalsProvider {
    /// How many updates a subscriber can fall behind before it loses the oldest of them, as with the sampler.
    public static var updateBufferLimit: Int {
        1024
    }

    private let vitals: DemoVitals
    private let clock: DemoClock

    /// Makes a provider of the hour that ends at the scenario's "now", on `clock`.
    public init(scenario: DemoScenario, clock: DemoClock) {
        self.init(vitals: DemoVitals(now: scenario.now), clock: clock)
    }

    /// Makes a provider of an hour that is not the sample day's, so a test can serve its own tables.
    init(vitals: DemoVitals, clock: DemoClock) {
        self.vitals = vitals
        self.clock = clock
    }

    /// What each source can tell: the live source's table on the Mac the copy guide describes. The same at every time.
    public func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        vitals.capabilities
    }

    /// The newest read of a source that the clock has reached and that is less than an hour old.
    public func latestSample(of id: MetricSourceID) async -> MetricSample? {
        guard let source = vitals.source(id), let newest = vitals.reads(of: source, at: clock.now).last else {
            return nil
        }
        return vitals.sample(of: source, secondsBeforeNow: newest)
    }

    /// Every metric of a source while the source has a read in the last hour: each read holds all of them.
    public func metrics(of id: MetricSourceID) async -> Set<MetricID> {
        guard let source = vitals.source(id), !vitals.reads(of: source, at: clock.now).isEmpty else { return [] }
        return Set(source.series.map(\.id))
    }

    /// The newest point of a metric in the last hour.
    public func latest(of metric: MetricID) async -> MetricPoint? {
        guard let (source, series) = vitals.series(metric),
              let newest = vitals.reads(of: source, at: clock.now).last
        else { return nil }
        return point(of: series, secondsBeforeNow: newest)
    }

    /// A metric's points at or after a date and in the last hour, oldest first.
    public func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        guard let (source, series) = vitals.series(metric) else { return [] }
        return vitals.reads(of: source, at: clock.now, since: date).map { point(of: series, secondsBeforeNow: $0) }
    }

    /// A metric's newest points in the last hour, at most `limit` of them, oldest first.
    public func points(of metric: MetricID, last limit: Int) async -> [MetricPoint] {
        guard let (source, series) = vitals.series(metric) else { return [] }
        return vitals.reads(of: source, at: clock.now).suffix(max(0, limit)).map {
            point(of: series, secondsBeforeNow: $0)
        }
    }

    /// None: the sample hour has no gaps.
    public func gaps(of _: MetricSourceID, since _: Date) async -> [ObservationGap] {
        []
    }

    /// A source's facts. The same at every time. `notCovered` for a source demo mode does not serve and for one
    /// without facts, as the battery source has none.
    public func facts<Facts: VitalsFacts>(_: Facts.Type) async -> Observed<Facts> {
        guard let facts = vitals.source(Facts.source)?.facts as? Facts else { return .unknown(.notCovered) }
        return .known(facts)
    }

    /// A new stream of the reads the clock reaches from now on, each once the clock reaches it, oldest first.
    ///
    /// Tables and facts do not change, so the stream carries only samples. It stays open after 10:02, as the
    /// sampler's does, until the demo ends or the subscriber stops. A subscriber that falls more than
    /// `updateBufferLimit` updates behind loses the oldest, as with the sampler: one that subscribes before the
    /// clock is moved to 10:02 is handed the hour's reads all at once.
    public func updates() async -> AsyncStream<VitalsUpdate> {
        makeUpdates().stream
    }

    /// The stream of `updates()` and the task that feeds it, which ends when the subscriber stops listening, so that
    /// a test can see it end.
    func makeUpdates() -> (stream: AsyncStream<VitalsUpdate>, feeder: Task<Void, Never>) {
        let reads = vitals.reads(after: clock.now)
        let (stream, continuation) = AsyncStream.makeStream(
            of: VitalsUpdate.self,
            bufferingPolicy: .bufferingNewest(Self.updateBufferLimit)
        )
        let feeder = Task { await feed(reads, into: continuation) }
        continuation.onTermination = { _ in feeder.cancel() }
        return (stream, feeder)
    }

    /// Reports each of `reads` to `continuation` once the clock reaches it, then waits for the demo to end. Stops at
    /// once when its task is cancelled, as when the subscriber stops listening: a clock that has already passed the
    /// remaining reads does not make it build them.
    func feed(_ reads: [DemoVitals.Read], into continuation: AsyncStream<VitalsUpdate>.Continuation) async {
        for read in reads {
            let reached = await clock.wait(until: vitals.time(secondsBeforeNow: read.secondsBeforeNow))
            guard reached, !Task.isCancelled else {
                continuation.finish()
                return
            }
            let source = vitals.sources[read.source]
            continuation.yield(.sampled(vitals.sample(of: source, secondsBeforeNow: read.secondsBeforeNow)))
        }
        _ = await clock.wait(until: .distantFuture)
        continuation.finish()
    }

    /// Accepted and ignored: the hour is fixed, read as if someone watched every source throughout.
    public func setAttention(_: VitalsAttention) async {}

    private func point(of series: DemoSeries, secondsBeforeNow seconds: Int) -> MetricPoint {
        MetricPoint(time: vitals.time(secondsBeforeNow: seconds), value: series.reading(seconds))
    }
}
