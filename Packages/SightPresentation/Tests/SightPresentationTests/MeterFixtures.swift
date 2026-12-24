// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI

extension MeterQuantizer {
    /// The picture of every row for a set of readings, as the meter shows it until a person turns a row off.
    mutating func picture(for readings: MeterReadings) -> MeterPicture {
        MeterPicture(levels(for: readings), showing: MeterRow.allCases)
    }
}

/// Readings as the meter receives them, made up for the tests: one point a second, each the newest of its metric.
enum Meter {
    /// A whole minute, so a test can say which minute a read falls in.
    static let start = Date(timeIntervalSinceReferenceDate: 60 * 13_000_000)

    /// A time some seconds after `start`.
    static func at(_ seconds: Int) -> Date {
        start.addingTimeInterval(TimeInterval(seconds))
    }

    /// Bytes per second in a kilobyte per second, the network row's unit of scale.
    static let kilobyte = 1000.0

    /// A metric read every second whose newest point, at `time`, is `value`, or a read that gave nothing.
    static func metric(_ unit: VitalUnit, _ value: Double?, at time: Date) -> VitalMetric {
        let reading: Observed<Double> = value.map { .known($0) } ?? .unknown(.notReported)
        return VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: 1, points: [VitalPoint(time: time, reading: reading)])
        )
    }

    /// The meter's readings at a time, each read at that time. The defaults are the copy guide's calm sample.
    static func readings(
        at time: Date,
        cpu: Double? = 0.23,
        memory: Double? = 0.61,
        pressure: MemoryPressureState = .notReadYet,
        received: Double? = 4_200_000,
        sent: Double? = 310_000
    ) -> MeterReadings {
        MeterReadings(
            now: time,
            cpu: metric(.fraction, cpu, at: time),
            memory: metric(.fraction, memory, at: time),
            memoryPressure: pressure,
            received: metric(.bytesPerSecond, received, at: time),
            sent: metric(.bytesPerSecond, sent, at: time)
        )
    }

    /// A series of rates read every second, one per time.
    static func series(_ rates: [(Date, Double?)]) -> VitalSeries {
        VitalSeries(readInterval: 1, points: rates.map { time, rate in
            VitalPoint(time: time, reading: rate.map { .known($0) } ?? .unknown(.notReported))
        })
    }
}
