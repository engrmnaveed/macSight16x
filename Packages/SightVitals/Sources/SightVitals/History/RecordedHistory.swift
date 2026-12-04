// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One metric's recorded history over a range: a bucket for every step, oldest first, and its source's gaps.
public struct RecordedHistory: Sendable, Codable, Equatable {
    /// The metric.
    public let metric: MetricID

    /// How long each bucket is.
    public let resolution: HistoryResolution

    /// A bucket for every step from the one that holds the range's start to the one that holds its end, oldest first.
    /// None is ever missing; a bucket with nothing known says so.
    public let buckets: [HistoryBucket]

    /// The gaps of the metric's source that overlap the range, oldest first.
    public let gaps: [ObservationGap]

    /// The time up to which history has been recorded, or `nil` when nothing has been. Buckets after it are unknown
    /// because they are not written yet.
    public let recordedThrough: Date?

    /// Makes a history.
    public init(
        metric: MetricID,
        resolution: HistoryResolution,
        buckets: [HistoryBucket],
        gaps: [ObservationGap],
        recordedThrough: Date?
    ) {
        self.metric = metric
        self.resolution = resolution
        self.buckets = buckets
        self.gaps = gaps
        self.recordedThrough = recordedThrough
    }
}
