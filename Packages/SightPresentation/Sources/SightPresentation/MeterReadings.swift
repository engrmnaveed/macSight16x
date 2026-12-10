// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// What the menu bar meter is worked out from at one moment: the sampler's metrics as views receive them.
///
/// The app builds one set per sampler wakeup, from the provider, and "now" from the same clock that stamps the points
/// (the Mac's, or demo mode's). Agents have no reading until M2.
public struct MeterReadings: Sendable, Hashable {
    /// The moment the readings stand for.
    public let now: Date

    /// `cpu.usage`: the share of all cores' time in use.
    public let cpu: VitalMetric

    /// `memory.used.share`: the share of physical memory in use.
    public let memory: VitalMetric

    /// Memory pressure, as the memory dropdown shows it. Unknown until the system first reports a change.
    public let memoryPressure: MemoryPressureState

    /// `network.received.rate`: bytes per second received over the interfaces the totals count.
    public let received: VitalMetric

    /// `network.sent.rate`: bytes per second sent over the same interfaces.
    public let sent: VitalMetric

    /// Makes a set of readings.
    public init(
        now: Date,
        cpu: VitalMetric,
        memory: VitalMetric,
        memoryPressure: MemoryPressureState,
        received: VitalMetric,
        sent: VitalMetric
    ) {
        self.now = now
        self.cpu = cpu
        self.memory = memory
        self.memoryPressure = memoryPressure
        self.received = received
        self.sent = sent
    }
}

/// A row's value now and when it was read, so that damping counts reads rather than wakeups.
struct MeterRowReading: Equatable {
    let value: Double
    let time: Date
}

extension VitalMetric {
    /// The current value with the time it was read, when there is one that can be right in the unit; `nil` for every
    /// other state (not read yet, unavailable, no reading, too old, or a value that cannot be right).
    func meterReading(at now: Date) -> MeterRowReading? {
        guard case let .value(reading) = state(at: now),
              let value = unit.value(of: reading),
              let point = series.current(at: now)
        else { return nil }
        return MeterRowReading(value: value, time: point.time)
    }
}
