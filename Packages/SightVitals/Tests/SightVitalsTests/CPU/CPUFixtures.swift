// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals

/// Made-up counters, contexts and checks shared by the CPU tests.
enum CPUFixtures {
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// A read with no read before it.
    static let first = SampleContext(time: date, sincePrevious: nil, isContinuous: false)
    /// A read one second after the previous one, with nothing between them.
    static let continuous = SampleContext(time: date, sincePrevious: .seconds(1), isContinuous: true)
    /// A read six seconds after the previous one, with a missed slot between them.
    static let afterHole = SampleContext(time: date, sincePrevious: .seconds(6), isContinuous: false)

    static let loads = LoadAverages(oneMinute: .known(2.5), fiveMinutes: .known(3), fifteenMinutes: .known(2.75))

    /// One core's counters: user, system, idle, nice.
    static func ticks(_ user: UInt32, _ system: UInt32, _ idle: UInt32, _ nice: UInt32 = 0) -> CPUTicks {
        CPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    static func snapshot(_ cores: [CPUTicks], loads: LoadAverages = loads) -> CPUSnapshot {
        CPUSnapshot(cores: cores, loadAverages: loads)
    }

    /// The readings for one read with this layout, checked against the source's own coverage.
    static func readings(
        from previous: CPUSnapshot?,
        to current: CPUSnapshot,
        context: SampleContext = continuous,
        layout: CoreLayout? = nil
    ) -> MetricReadings {
        CPUUsage.readings(previous: previous, current: current, context: context, layout: layout)
    }

    /// The four readings of one group, in the order usage, user, system, idle.
    static func group(
        _ readings: MetricReadings,
        _ names: CPUUsage.Names,
        _ instance: MetricInstance? = nil
    ) -> [Observed<Double>?] {
        names.all.map { readings[MetricID($0, instance: instance)] }
    }

    /// The four known readings of a group, or `nil` when any is missing or unknown.
    static func shares(
        _ readings: MetricReadings,
        _ names: CPUUsage.Names,
        _ instance: MetricInstance? = nil
    ) -> [Double]? {
        var values: [Double] = []
        for reading in group(readings, names, instance) {
            guard case let .known(value) = reading else { return nil }
            values.append(value)
        }
        return values
    }

    static let unknownGroup: [Observed<Double>?] = Array(repeating: .unknown(.notReported), count: 4)

    /// Whether two lists of shares are equal to within rounding.
    static func close(_ lhs: [Double]?, _ rhs: [Double], within tolerance: Double = 1e-12) -> Bool {
        guard let lhs, lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { abs($0 - $1) <= tolerance }
    }
}
