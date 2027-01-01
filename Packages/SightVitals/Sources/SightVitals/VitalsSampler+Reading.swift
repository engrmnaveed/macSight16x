// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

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

    private func unsubscribe(_ key: Int) {
        subscribers[key] = nil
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

    func chartPoints(of metric: MetricID, startingAt start: Date) async -> [MetricPoint] {
        history.points(of: metric, since: start.addingTimeInterval(-MetricHistory.allowance), after: chartCutoff())
    }

    func chartGaps(of source: MetricSourceID, startingAt start: Date) async -> [ObservationGap] {
        history.gaps(of: source, since: start.addingTimeInterval(-MetricHistory.allowance), after: chartCutoff())
    }
}

extension VitalsSampler {
    /// Points at or before this date are more than an hour old.
    private func historyCutoff() -> Date {
        clock.date(at: clock.now).addingTimeInterval(-MetricHistory.hour)
    }

    private func chartCutoff() -> Date {
        clock.date(at: clock.now).addingTimeInterval(-MetricHistory.span)
    }
}
