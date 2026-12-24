// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Turns the vitals into the meter's levels: one from 0 to 4 per row, damped at the boundaries. Every row is worked
/// out, the ones a person turned off too, so that one comes back at its level.
///
/// The rows follow design-system §3, with the provisional boundaries of `MeterBoundaries`:
/// - **CPU**: one cell per 25 percent of total load.
/// - **Memory**: three cells at warning pressure and four at critical; otherwise, and while pressure is not known yet,
///   one cell below half the memory in use and two from half.
/// - **Network**: received plus sent, on a log scale from 1 KB/s to the last hour's peak. The peak is kept as the
///   highest rate of each of the last 60 minutes, filled from the hour at start (`recordNetworkHour`).
/// - **Agents**: one cell for each agent or bot that runs now, idle or not, four meaning four or more. It is a count,
///   so it is not damped: a session that began or ended shows at once.
///
/// A row with no current value is unlit (docs/decisions.md #43). A row changes level only past the damping of
/// spike S5 §6.2 (`MeterRowDamper`). The quantizer keeps that state from one set of readings to the next, so one value
/// serves the meter for as long as it runs.
public struct MeterQuantizer: Sendable {
    private var cpu = MeterRowDamper()
    private var memory = MeterRowDamper()
    private var network = MeterRowDamper()
    private var peak = NetworkPeak()

    /// Makes a quantizer that has seen nothing yet.
    public init() {}

    /// Fills the network peak from the hour the sampler already holds, as the app starts.
    ///
    /// Only reads at which both directions have a value that can be right count, paired by the time they were read.
    /// A read after now does not count, and one older than the hour that ends now stops counting with it.
    public mutating func recordNetworkHour(received: VitalSeries, sent: VitalSeries, now: Date) {
        var sentByTime: [Date: Double] = [:]
        for point in sent.points {
            if case let .known(reading) = point.reading, let rate = VitalUnit.bytesPerSecond.value(of: reading) {
                sentByTime[point.time] = rate
            }
        }
        for point in received.points {
            guard case let .known(reading) = point.reading,
                  let rate = VitalUnit.bytesPerSecond.value(of: reading),
                  let sentRate = sentByTime[point.time]
            else { continue }
            peak.record(rate + sentRate, at: point.time, now: now)
        }
    }

    /// Forgets the network peak: the row is measured by what comes from now on.
    public mutating func forgetNetworkHour() {
        peak = NetworkPeak()
    }

    /// Every row's level for a set of readings. Call it once per sampler wakeup, with every row's newest reading.
    public mutating func levels(for readings: MeterReadings) -> MeterLevels {
        let cpuLevel = Self.level(
            readings.cpu.meterReading(at: readings.now),
            &cpu,
            levels: MeterBoundaries.cpuLevel(share:)
        )
        let memoryLevel = memoryRow(readings)
        let networkLevel = networkRow(readings)
        return MeterLevels(
            cpu: cpuLevel,
            memory: memoryLevel,
            network: networkLevel,
            agents: Self.agentsRow(readings.agents)
        )
    }

    /// A cell for each that runs, up to four; none lit where nothing counts them or how many run is not known.
    private static func agentsRow(_ agents: Observed<RunningAgents>?) -> Int {
        guard case let .known(running)? = agents else { return 0 }
        return min(running.total, MeterPicture.size)
    }

    private mutating func memoryRow(_ readings: MeterReadings) -> Int {
        // The share's damping runs at every read, so it is current when pressure goes back to normal.
        let share = Self.level(
            readings.memory.meterReading(at: readings.now),
            &memory,
            levels: MeterBoundaries.memoryLevel(share:)
        )
        switch readings.memoryPressure {
        case .elevated: return 3
        case .high: return 4
        case .notReadYet, .unavailable, .noReading, .normal: return share
        }
    }

    private mutating func networkRow(_ readings: MeterReadings) -> Int {
        let now = readings.now
        guard let received = readings.received.meterReading(at: now),
              let sent = readings.sent.meterReading(at: now)
        else {
            network.clear()
            return 0
        }
        let rate = received.value + sent.value
        let time = max(received.time, sent.time)
        peak.record(rate, at: time, now: now)
        let top = max(peak.peak(at: now) ?? rate, rate)
        let position = MeterBoundaries.networkPosition(rate: rate, peak: top)
        return network.take(
            MeterRowReading(value: position, time: time),
            levels: MeterBoundaries.networkLevel(position:)
        )
    }

    /// A row's level from its reading, through its damper; unlit, with the damper cleared, when there is none.
    private static func level(
        _ reading: MeterRowReading?,
        _ damper: inout MeterRowDamper,
        levels: (Double) -> Int
    ) -> Int {
        guard let reading else {
            damper.clear()
            return 0
        }
        return damper.take(reading, levels: levels)
    }
}
