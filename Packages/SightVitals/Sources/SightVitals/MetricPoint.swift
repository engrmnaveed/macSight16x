// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One metric's reading at one time.
public struct MetricPoint: Sendable, Codable, Equatable {
    /// When the read began, on the Mac's clock.
    public let time: Date

    /// The reading, or why there is none.
    public let value: Observed<Double>

    /// Makes a point.
    public init(time: Date, value: Observed<Double>) {
        self.time = time
        self.value = value
    }
}
