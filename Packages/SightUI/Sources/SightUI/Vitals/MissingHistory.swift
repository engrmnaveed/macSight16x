// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Why a chart has no history from before the sampler's own readings, and what it shows instead (`ChartNote`).
public struct MissingHistory: Sendable, Codable, Hashable {
    /// Why there is no history.
    public enum Reason: String, Sendable, Codable, Hashable {
        /// There is no history to read: the metrics store did not open, or demo mode has none.
        case notOpen
        /// The history could not be read.
        case notRead
    }

    /// What the chart shows instead: the sampler's own readings.
    public enum Shown: Sendable, Codable, Hashable {
        /// The whole last hour: the sampler holds it.
        case lastHour
        /// What Sight has read since a time, less than the last hour.
        case since(Date)
        /// Nothing: Sight has read nothing for the chart yet.
        case nothing
    }

    /// Why there is no history.
    public let reason: Reason

    /// What the chart shows instead.
    public let shown: Shown

    /// Makes an account of missing history.
    public init(reason: Reason, shown: Shown) {
        self.reason = reason
        self.shown = shown
    }
}
