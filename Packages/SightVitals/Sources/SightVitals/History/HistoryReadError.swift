// SPDX-License-Identifier: Apache-2.0

/// Why recorded history could not be read.
public enum HistoryReadError: Error, Sendable, Equatable {
    /// The history is closed or was never opened.
    case unavailable
    /// The range holds more buckets than one read returns. Ask for a coarser resolution or a shorter range.
    case rangeTooLarge(buckets: Int, limit: Int)
    /// The read itself failed.
    case readFailed
}
