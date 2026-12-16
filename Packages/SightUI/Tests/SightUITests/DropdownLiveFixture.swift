// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI

/// The CPU and memory dropdowns as Glance's feed gives them, second by second, on a busy Mac (docs/engineering/
/// views.md §6.10): the chart's lines read every second for the hour and the minute before it (`DropdownTails`), every
/// value wandering every second, the load averages changing every five seconds, and a per-process pass every two
/// seconds, whose figures move too. Seeded, so every run gives the same models. The top users are the samples' rows,
/// with their figures scaled at each pass; the rest is made up.
enum LiveDropdown {
    /// The first second: the samples' 10:02, a whole minute.
    static let start = VitalsFixture.now

    /// How long after its second's readings a model is built.
    static let lag: TimeInterval = 0.3

    /// A seeded number from 0 up to 1 for a line at a second: the same every time it is asked for.
    static func noise(_ line: Int, _ second: Int) -> Double {
        var random = SplitMix64(seed: UInt64(bitPattern: Int64(line) &* 1_000_003 &+ Int64(second) &+ 0x5EED))
        return random.unit()
    }

    /// A share that wanders around a level, read at a second.
    static func share(_ line: Int, _ second: Int, around level: Double) -> Double {
        min(max(level + (noise(line, second) - 0.5) / 10, 0), 1)
    }

    /// A metric read every second from `first` through `last` seconds after the start.
    static func metric(
        _ unit: VitalUnit,
        from first: Int,
        through last: Int,
        value: (Int) -> Double
    ) -> VitalMetric {
        VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: 1, points: (first ... last).map { second in
                VitalPoint(time: start.addingTimeInterval(Double(second)), reading: .known(value(second)))
            })
        )
    }

    /// The figures of a list scaled for the pass at a second, as a new pass moves them.
    static func scaled(_ list: Observed<ProcessList>, pass: Int, line: Int) -> Observed<ProcessList> {
        guard case let .known(list) = list else { return list }
        let factor = 0.8 + noise(line, pass) * 0.4
        return .known(ProcessList(
            measure: list.measure,
            rows: list.rows.map {
                ProcessList.Row(
                    id: $0.id,
                    name: $0.name,
                    figure: $0.figure * factor,
                    members: $0.members,
                    moreMembers: $0.moreMembers
                )
            },
            scope: list.scope,
            notReadable: list.notReadable,
            unranked: list.unranked,
            notInList: list.notInList
        ))
    }

    /// The pass the list comes from at a second: one every two seconds.
    static func pass(at second: Int) -> Int {
        second - ((second % 2) + 2) % 2
    }

    // MARK: CPU

    /// A7a at `second` seconds after the start, built `lag` after its readings.
    static func cpu(at second: Int) -> CPUDropdown {
        let sample = DropdownSamples.cpu
        let user = { (second: Int) in share(1, second, around: 0.17) }
        let system = { (second: Int) in share(2, second, around: 0.06) }
        let pass = pass(at: second)
        return CPUDropdown(
            usage: metric(.fraction, from: second - 68, through: second) { user($0) + system($0) },
            user: metric(.fraction, from: second - 3660, through: second, value: user),
            system: metric(.fraction, from: second - 3660, through: second, value: system),
            cores: (0 ..< 12).map { core in
                metric(.fraction, from: second - 68, through: second) { share(10 + core, $0, around: 0.25) }
            },
            loadAverages: [2.41, 2.18, 1.96].enumerated().map { index, level in
                // The kernel works the load averages out every five seconds.
                metric(.load, from: second - 68, through: second) { second in
                    let block = second - ((second % 5) + 5) % 5
                    return level + (noise(30 + index, block) - 0.5) / 5
                }
            },
            coreCount: sample.coreCount,
            bootTime: sample.bootTime,
            topUsers: scaled(sample.topUsers, pass: pass, line: 40),
            topUsersTime: start.addingTimeInterval(Double(pass)),
            now: start.addingTimeInterval(Double(second) + lag)
        )
    }

    // MARK: Memory

    static let gibibyte = 1_073_741_824.0

    /// A7b at `second` seconds after the start, built `lag` after its readings.
    static func memory(at second: Int) -> MemoryDropdown {
        let sample = DropdownSamples.memory
        let bytes = { (line: Int, level: Double) in
            { (second: Int) in (level + (noise(line, second) - 0.5) / 4) * gibibyte }
        }
        let used = bytes(50, 15)
        let pass = pass(at: second)
        return MemoryDropdown(
            usedShare: metric(.fraction, from: second - 68, through: second) { used($0) / (24 * gibibyte) },
            used: metric(.memoryBytes, from: second - 68, through: second, value: used),
            app: metric(.memoryBytes, from: second - 3660, through: second, value: bytes(51, 9.8)),
            wired: metric(.memoryBytes, from: second - 3660, through: second, value: bytes(52, 3.1)),
            compressed: metric(.memoryBytes, from: second - 3660, through: second, value: bytes(53, 1.7)),
            swapUsed: sample.swapUsed,
            swapTotal: metric(.memoryBytes, from: second - 68, through: second) { _ in 0 },
            pressure: .normal,
            installed: sample.installed,
            topUsers: scaled(sample.topUsers, pass: pass, line: 54),
            topUsersTime: start.addingTimeInterval(Double(pass)),
            now: start.addingTimeInterval(Double(second) + lag)
        )
    }
}
