// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Where the vitals views read history older than the sampler's last hour from.
///
/// The metrics store provides it from its database. Demo mode can provide it from fixtures. Code that reads history
/// depends on this protocol and needs neither the database nor its library.
public protocol VitalsHistoryProvider: Sendable {
    /// The most buckets one read returns for one metric.
    var bucketLimit: Int { get }

    /// Each metric's history over a range, one bucket per step of the resolution. A metric with no recorded history
    /// gets a history whose buckets are all unknown.
    func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) async throws(HistoryReadError) -> [MetricID: RecordedHistory]

    /// The recorded metrics with a name, with whatever instances they had: the interfaces, volumes and cores that
    /// have history, including ones that are gone now.
    func metrics(named name: MetricName) async throws(HistoryReadError) -> [MetricID]
}
