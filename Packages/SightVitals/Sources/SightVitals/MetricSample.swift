// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What one read of a source returned, with the source and the time the read began.
public struct MetricSample: Sendable, Codable, Equatable {
    /// The source that was read.
    public let source: MetricSourceID

    /// When the read began, on the Mac's clock.
    public let time: Date

    /// A reading for each metric the source read.
    public let readings: MetricReadings

    /// Makes a sample.
    public init(source: MetricSourceID, time: Date, readings: MetricReadings) {
        self.source = source
        self.time = time
        self.readings = readings
    }
}
