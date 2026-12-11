// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// A history store a test writes: each bucket's content from a closure, how far it has recorded, and whether a read
/// fails. It counts the reads it answers.
actor FixtureHistory: VitalsHistoryProvider {
    typealias Content = @Sendable (MetricID, Date, HistoryResolution) -> HistoryBucket.Content

    private let content: Content
    private let recordedThrough: Date?
    private var failure: HistoryReadError?

    /// The resolutions of the reads answered, in order.
    private(set) var reads: [HistoryResolution] = []

    /// The metrics each read answered asked for, in order.
    private(set) var metricsRead: [Set<MetricID>] = []

    /// Makes a store whose buckets hold `content` and that has recorded through a time.
    init(recordedThrough: Date? = nil, content: @escaping Content = { _, _, _ in .unknown(.notReported) }) {
        self.recordedThrough = recordedThrough
        self.content = content
    }

    /// A store that knows every metric at one value in every bucket that ends by `through`, and nothing after.
    static func known(_ value: Double, through: Date) -> FixtureHistory {
        FixtureHistory(recordedThrough: through) { _, start, resolution in
            start.addingTimeInterval(resolution.interval) <= through ? History.summary(value) : History.unknown
        }
    }

    /// Makes every later read fail.
    func fail(with error: HistoryReadError) {
        failure = error
    }

    nonisolated var bucketLimit: Int {
        10000
    }

    func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        if let failure {
            throw failure
        }
        let starts = resolution.bucketStarts(covering: range)
        guard starts.count <= bucketLimit else {
            throw .rangeTooLarge(buckets: starts.count, limit: bucketLimit)
        }
        reads.append(resolution)
        metricsRead.append(Set(metrics))
        var histories: [MetricID: RecordedHistory] = [:]
        for metric in metrics {
            histories[metric] = RecordedHistory(
                metric: metric,
                resolution: resolution,
                buckets: starts.map { HistoryBucket(start: $0, content: content(metric, $0, resolution)) },
                gaps: [],
                recordedThrough: recordedThrough
            )
        }
        return histories
    }

    func metrics(named _: MetricName) throws(HistoryReadError) -> [MetricID] {
        []
    }
}
