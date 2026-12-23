// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// What the metrics store gave for one metric over a chart's range.
public enum StoredHistory: Sendable, Equatable {
    /// Nothing was asked: the sampler's points cover the whole window (`HistorySeries.request(for:now:tails:)`).
    case notRead
    /// The store has not answered yet: it is still opening, or its read is under way. Nothing can be said about what
    /// lies before the sampler's points, neither that it is missing nor that the record begins with them.
    case notAnswered
    /// The store's buckets over the range.
    case recorded(RecordedHistory)
    /// There is no history to read: the store did not open, or demo mode has none.
    case unavailable
    /// A read failed, or the range was too large at every tier.
    case readFailed

    /// The recorded history, if there is one.
    var recorded: RecordedHistory? {
        if case let .recorded(history) = self {
            return history
        }
        return nil
    }
}
