// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The sample vitals' history: thirty-one days that end at the sample day's "now", 10:02, for every metric
/// `DemoVitalsProvider` serves, laid out as the metrics store lays out what it has recorded.
///
/// The last hour is the sample hour's own readings, bucketed as the store would bucket them, so the charts meet the
/// hour without a step. Before it is made-up history of the same Apple silicon laptop: a daily rhythm, quieter
/// weekends, bursts of traffic, a battery that runs down and charges over each day, and one stretch of a few hours
/// in the early morning in which Sight was not running, so a chart has a break to draw. Nothing is random, nothing
/// reads a clock or the Mac, and the same call gives the same buckets on every run and every machine.
///
/// It records as far as the demo clock has reached, to the whole minute, as the store records through the minute it
/// last pulled: before the clock reaches 10:02 the newest buckets are not written yet, and past 10:02 nothing new is.
public struct DemoHistoryProvider: VitalsHistoryProvider {
    private let history: DemoHistory
    private let clock: DemoClock

    /// Makes a provider of the history that ends at the scenario's "now", on `clock`.
    public init(scenario: DemoScenario, clock: DemoClock) {
        self.init(vitals: DemoVitals(now: scenario.now), clock: clock)
    }

    /// Makes a provider of the history of an hour that is not the sample day's, so a test can serve its own tables.
    init(vitals: DemoVitals, clock: DemoClock) {
        history = DemoHistory(vitals: vitals)
        self.clock = clock
    }

    /// The most buckets one read returns for one metric, as the store's.
    public var bucketLimit: Int {
        DemoHistory.bucketLimit
    }

    /// Each metric's history over a range, one bucket per step of the resolution. A metric demo mode does not serve
    /// gets a history whose buckets are all unknown, as one the store has not recorded does.
    public func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) async throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        try history.history(of: metrics, in: range, resolution: resolution, clockTime: clock.now)
    }

    /// The metrics demo mode serves with a name, with their instances.
    public func metrics(named name: MetricName) async throws(HistoryReadError) -> [MetricID] {
        history.metrics(named: name)
    }
}
