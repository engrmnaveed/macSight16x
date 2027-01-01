// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Where the meter, the vitals views, alerts and the metrics store read vitals from.
///
/// `VitalsSampler` provides them from live sources. Demo mode provides them from a fixed hour of history. Code that
/// reads vitals depends on this protocol and does not know which is running.
public protocol VitalsProvider: Sendable {
    /// What each source can tell, as last reported.
    func capabilities() async -> [MetricSourceID: SourceCapabilities]

    /// The newest sample of a source in the last hour, or `nil` when it has none.
    func latestSample(of source: MetricSourceID) async -> MetricSample?

    /// The metrics of a source that have points in the last hour, whether or not they still appear in its samples:
    /// an interface that was up for a minute is among them until its points are an hour old.
    func metrics(of source: MetricSourceID) async -> Set<MetricID>

    /// The newest point of a metric in the last hour, or `nil` when it has none.
    func latest(of metric: MetricID) async -> MetricPoint?

    /// A metric's points at or after a date and in the last hour, oldest first.
    func points(of metric: MetricID, since date: Date) async -> [MetricPoint]

    /// A metric's newest points in the last hour, at most `limit` of them, oldest first.
    func points(of metric: MetricID, last limit: Int) async -> [MetricPoint]

    /// A source's gaps that end at or after a date and in the last hour, oldest first. A gap ends where the next read
    /// was due when it was recorded; a point that comes sooner ends it there, so treat the first point inside a gap
    /// as its end. A gap already published is not rewritten.
    func gaps(of source: MetricSourceID, since date: Date) async -> [ObservationGap]

    /// The hour chart alone looks further back to find the read just before its left edge and any intervening gap.
    func chartPoints(of metric: MetricID, startingAt start: Date) async -> [MetricPoint]
    func chartGaps(of source: MetricSourceID, startingAt start: Date) async -> [ObservationGap]

    /// A source's facts as last read: what it can tell that is not a number changing over time. Never touches the
    /// system. `notCovered` when there is no such source, it is unavailable, or it has no such facts; `notReported`
    /// when they have not been read yet. The facts of the previous run are given until the new run has read them. A
    /// screen reads them again when `factsChanged` comes for their source.
    func facts<Facts: VitalsFacts>(_ type: Facts.Type) async -> Observed<Facts>

    /// A new stream of everything recorded from now on: samples, gaps, capability changes, changes of facts and erases
    /// of the hour.
    func updates() async -> AsyncStream<VitalsUpdate>

    /// Says which sources someone is looking at, so they are read more often.
    func setAttention(_ attention: VitalsAttention) async
}

public extension VitalsProvider {
    func chartPoints(of metric: MetricID, startingAt start: Date) async -> [MetricPoint] {
        await points(of: metric, since: start.addingTimeInterval(-MetricHistory.allowance))
    }

    func chartGaps(of source: MetricSourceID, startingAt start: Date) async -> [ObservationGap] {
        await gaps(of: source, since: start.addingTimeInterval(-MetricHistory.allowance))
    }

    /// What one source can tell, as last reported, or `nil` before it has been asked.
    func capabilities(of source: MetricSourceID) async -> SourceCapabilities? {
        await capabilities()[source]
    }
}
