// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One bucket of one metric's recorded history.
public struct HistoryBucket: Sendable, Codable, Equatable {
    /// What a bucket holds.
    public enum Content: Sendable, Codable, Equatable {
        /// At least one known reading, summarized.
        case summary(BucketSummary)
        /// No reading fell in the bucket because none was due: the source is read less often than the bucket is long
        /// and was read just before and just after it, with nothing missed in between. A chart draws its line across.
        case noReadDue
        /// Nothing is known: the readings were unknown, the source was not read, or the time is not recorded yet.
        /// A chart breaks its line here.
        case unknown(UnknownReason)
    }

    /// When the bucket starts.
    public let start: Date

    /// What the bucket holds.
    public let content: Content

    /// Makes a bucket.
    public init(start: Date, content: Content) {
        self.start = start
        self.content = content
    }

    /// The summary, or `nil` when the bucket has no known reading.
    public var summary: BucketSummary? {
        if case let .summary(summary) = content {
            return summary
        }
        return nil
    }
}
