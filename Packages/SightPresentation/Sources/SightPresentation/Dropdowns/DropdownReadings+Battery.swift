// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// What the battery dropdown shows (A7e; docs/engineering/views.md §6.7, §6.9).
extension DropdownReadings {
    /// The charge over the hour, the state with its time, the maximum capacity and the condition where the battery
    /// publishes them, and the top users by power.
    func battery() async -> BatteryDropdown {
        let source = await source(BatteryMetric.source)
        let charge = line(MetricID(BatteryMetric.charge), .fraction, from: source)
        // States and times, not shares: the unit only carries them to their words.
        let state = await recent(MetricID(BatteryMetric.state), .fraction, from: source)
        let health = await recent(MetricID(BatteryMetric.health), .fraction, from: source)
        return await BatteryDropdown(
            charge: charge,
            state: VitalsMapping.batteryState(state, at: now),
            timeToEmpty: time(BatteryMetric.timeToEmpty, beside: [charge, state], from: source),
            timeToFull: time(BatteryMetric.timeToFull, beside: [charge, state], from: source),
            maximumCapacity: recent(MetricID(BatteryMetric.maximumCapacity), .fraction, from: source),
            condition: VitalsMapping.batteryCondition(health, at: now),
            topUsers: topUsers,
            now: now
        )
    }

    /// A time the system estimates, as read, when its reading stands for now and is no older than those of the charge
    /// and the state it is shown beside. The view shows a time with no age of its own, so an older one would pass for
    /// the present estimate next to a fresh charge.
    private func time(
        _ name: MetricName,
        beside others: [VitalMetric],
        from source: Source
    ) async -> Observed<TimeInterval> {
        let time = await recent(MetricID(name), .fraction, from: source)
        switch time.state(at: now) {
        case .unavailable:
            return .unknown(.notCovered)
        case .notReadYet, .noReading:
            return .unknown(.notReported)
        case let .value(seconds):
            let read = { (metric: VitalMetric) in metric.series.current(at: now)?.time }
            guard let own = read(time), others.compactMap(read).allSatisfy({ own >= $0 }) else {
                return .unknown(.notReported)
            }
            return .known(seconds)
        }
    }
}
