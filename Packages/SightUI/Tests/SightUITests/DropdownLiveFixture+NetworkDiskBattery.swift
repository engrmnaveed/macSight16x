// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI

/// The network, disk and battery dropdowns as Glance's feed gives them, second by second, on a busy Mac: the network's
/// and the drives' rates read every second and wandering every second, the volumes' space read every ten seconds, the
/// battery every five, and a per-process pass every two seconds, each at its source's interval while it is watched.
extension LiveDropdown {
    /// The last second at or before a second at which a source read every `interval` seconds was read.
    static func read(every interval: Int, by second: Int) -> Int {
        second - ((second % interval) + interval) % interval
    }

    /// A metric read every `interval` seconds, from the first read at or after `first` through the last by `last`.
    static func metric(
        _ unit: VitalUnit,
        every interval: Int,
        from first: Int,
        through last: Int,
        value: (Int) -> Double
    ) -> VitalMetric {
        let reads = stride(from: read(every: interval, by: first + interval - 1), through: last, by: interval)
        return VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: TimeInterval(interval), points: reads.map { second in
                VitalPoint(time: start.addingTimeInterval(Double(second)), reading: .known(value(second)))
            })
        )
    }

    /// A rate that wanders around a level, read every second of the hour and the minute before it.
    static func rate(_ line: Int, at second: Int, around level: Double) -> VitalMetric {
        metric(.bytesPerSecond, from: second - 3660, through: second) { level * (0.6 + noise(line, $0) * 0.8) }
    }

    // MARK: Network

    /// A7c at `second` seconds after the start, built `lag` after its readings; the address does not change.
    static func network(at second: Int) -> NetworkDropdown {
        NetworkDropdown(
            received: rate(60, at: second, around: 4_200_000),
            sent: rate(61, at: second, around: 310_000),
            isOffline: false,
            ports: NetworkDropdownSamples.ports,
            now: start.addingTimeInterval(Double(second) + lag)
        )
    }

    // MARK: Disk

    /// A7d at `second` seconds after the start. The startup volume's free space moves by some hundred megabytes at
    /// each read, which its line, in whole gigabytes, does not always show; the other volume's does not move.
    static func disk(at second: Int) -> DiskDropdown {
        let sample = DiskDropdownSamples.disk
        let volume = { (volume: DiskDropdown.Volume, free: (Int) -> Double) in
            DiskDropdown.Volume(
                instance: volume.instance,
                name: volume.name,
                isStartup: volume.isStartup,
                isInternal: volume.isInternal,
                available: metric(.bytes, every: 10, from: second - 123, through: second, value: free),
                total: volume.total
            )
        }
        return DiskDropdown(
            read: rate(70, at: second, around: 18_000_000),
            write: rate(71, at: second, around: 6_000_000),
            volumes: .known([
                volume(DiskDropdownSamples.macintoshHD) { 412e9 + (noise(72, $0) - 0.5) * 1e9 },
                volume(DiskDropdownSamples.backup) { _ in 1.2e12 },
            ]),
            topUsers: scaled(sample.topUsers, pass: pass(at: second), line: 73),
            now: start.addingTimeInterval(Double(second) + lag)
        )
    }

    // MARK: Battery

    /// A7e at `second` seconds after the start, on battery: the charge falls a percent every four minutes, and the
    /// system's estimate moves by whole minutes every quarter of a minute.
    static func battery(at second: Int) -> BatteryDropdown {
        let sample = BatteryDropdownSamples.battery
        let quarter = read(every: 15, by: second)
        return BatteryDropdown(
            charge: metric(.fraction, every: 5, from: second - 3660, through: second) { second in
                0.78 - Double(read(every: 240, by: second) / 240) / 100
            },
            state: .onBattery,
            timeToEmpty: .known(BatteryDropdownSamples.timeToEmpty + (noise(80, quarter) * 10).rounded() * 60),
            maximumCapacity: metric(.fraction, every: 5, from: second - 128, through: second) { _ in 0.91 },
            condition: sample.condition,
            topUsers: scaled(sample.topUsers, pass: pass(at: second), line: 81),
            now: start.addingTimeInterval(Double(second) + lag)
        )
    }
}
