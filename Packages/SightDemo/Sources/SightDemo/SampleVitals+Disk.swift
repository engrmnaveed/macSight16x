// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One sample volume and its space, in bytes, as curves.
struct SampleVolume: Sendable {
    let volume: DiskVolume
    let total: VitalsCurve
    let available: VitalsCurve
    let free: VitalsCurve
}

/// One sample drive and its two counters.
struct SampleDrive: Sendable {
    let drive: DiskDrive
    let read: DemoCounter
    let written: DemoCounter
}

extension SampleVitals {
    /// The startup volume, with 412 GB free of 994 GB at now (the guide), and the external "Backup" volume with
    /// 1.2 TB free of 2.0 TB (A7d), which nothing uses this hour. "Free" is what Finder shows: the available space,
    /// which counts what the system can clear. The space that can be written at once is a little less.
    static let volumes = [
        SampleVolume(
            volume: volume(1, "Macintosh HD", isStartup: true, isInternal: true),
            total: space(seed: 401, [(now, 994e9)]),
            available: space(seed: 402, ripple: 2e6, shape: SampleHistory.freeSpace, [
                (at(9, 2), 413.8e9), (at(9, 14), 413.6e9), (at(9, 15), 413.5e9), (at(9, 40), 412.7e9), (now, 412e9),
            ]),
            free: space(seed: 403, ripple: 2e6, shape: SampleHistory.freeSpace, [
                (at(9, 2), 406.9e9), (at(9, 15), 406.6e9), (now, 405.1e9),
            ])
        ),
        SampleVolume(
            volume: volume(2, "Backup", isStartup: false, isInternal: false),
            total: space(seed: 404, [(now, 2e12)]),
            available: space(seed: 405, [(now, 1.2e12)]),
            free: space(seed: 406, [(now, 1.19e12)])
        ),
    ]

    /// The internal drive, read at 18 MB/s and written at 6.0 MB/s at now (A7d), busiest during the install at
    /// 09:14; and the drive that holds "Backup", idle all hour. Counts since each driver started are made up.
    static let drives = [
        SampleDrive(
            drive: DiskDrive(name: ObservedString("disk0"), location: .known(.builtIn), isVirtual: .known(false)),
            read: DemoCounter(
                1_834_212_655_104,
                rate: bytesPerSecond(seed: 411, ripple: 0.4, shape: SampleHistory.driveRead, [
                    (at(9, 2), 900_000), (at(9, 12), 900_000), (at(9, 12, 4), 6_000_000), (at(9, 12, 15), 1_000_000),
                    (at(9, 14), 900_000), (at(9, 14, 3), 24_000_000), (at(9, 14, 30), 24_000_000),
                    (at(9, 14, 35), 1_100_000), (at(10, 1, 55), 1_000_000), (at(10, 1, 58), 18_000_000),
                    (now, 18_000_000),
                ])
            ),
            written: DemoCounter(
                2_306_501_222_400,
                rate: bytesPerSecond(seed: 412, ripple: 0.4, shape: SampleHistory.driveWrite, [
                    (at(9, 2), 400_000), (at(9, 14), 400_000), (at(9, 14, 3), 38_000_000), (at(9, 14, 30), 38_000_000),
                    (at(9, 14, 35), 600_000), (at(9, 31), 500_000), (at(10, 1, 55), 500_000),
                    (at(10, 1, 58), 6_000_000), (now, 6_000_000),
                ])
            )
        ),
        SampleDrive(
            drive: DiskDrive(name: ObservedString("disk4"), location: .known(.external), isVirtual: .known(false)),
            read: DemoCounter(4_118_528_000, rate: bytesPerSecond(seed: 413, [(now, 0)])),
            written: DemoCounter(61_440_000_000, rate: bytesPerSecond(seed: 414, [(now, 0)]))
        ),
    ]

    /// A local volume, known by a made-up identifier in the place of its file system's UUID.
    static func volume(_ number: Int, _ name: String, isStartup: Bool, isInternal: Bool) -> DiskVolume {
        DiskVolume(
            instance: .named(ObservedString(DemoIdentifier.uuid(.volume, number).uuidString)),
            name: .known(ObservedString(name)),
            isStartup: .known(isStartup),
            isInternal: .known(isInternal),
            isRemovable: .known(false),
            isLocal: true
        )
    }

    /// A space in whole blocks, in decimal bytes as storage is counted.
    static func space(
        seed: UInt64,
        ripple: Double = 0,
        shape: HistoryShape? = nil,
        _ anchors: [(Int, Double)]
    ) -> VitalsCurve {
        VitalsCurve(seed: seed, ripple: .absolute(ripple), step: .multiple(block), shape: shape, anchors)
    }

    /// The disk space source, read every ten seconds while watched, as the live source asks.
    static func diskSpace() -> DemoSourceVitals {
        let series = volumes.flatMap { sample in
            let instance = sample.volume.instance
            let total = sample.total
            let free = sample.free
            return [
                DemoSeries(DiskSpaceMetrics.total, instance, curve: total),
                DemoSeries(DiskSpaceMetrics.free, instance, curve: free),
                DemoSeries(DiskSpaceMetrics.available, instance, curve: sample.available),
                DemoSeries(DiskSpaceMetrics.used, instance) {
                    total.value(secondsBeforeNow: $0) - free.value(secondsBeforeNow: $0)
                },
            ]
        }
        return DemoSourceVitals(
            id: DiskSpaceFacts.source,
            capabilities: SourceCapabilities(coverage: exact(DiskSpaceMetrics.all), rule: DiskSpaceMetrics.rule),
            facts: DiskSpaceFacts(volumes: volumes.map(\.volume)),
            series: series
        )
    }

    /// The disk activity source. Both drives count in the totals: neither is virtual.
    static func diskIO() -> DemoSourceVitals {
        let all = drives
        var series = [
            DemoSeries(DiskIOMetrics.readRate) { second in
                all.reduce(0) { $0 + $1.read.rate(secondsBeforeNow: second) }
            },
            DemoSeries(DiskIOMetrics.writeRate) { second in
                all.reduce(0) { $0 + $1.written.rate(secondsBeforeNow: second) }
            },
        ]
        for sample in all {
            let instance = sample.drive.instance
            let read = sample.read
            let written = sample.written
            series += [
                DemoSeries(DiskIOMetrics.driveReadRate, instance, curve: read.rate),
                DemoSeries(DiskIOMetrics.driveWriteRate, instance, curve: written.rate),
                DemoSeries(DiskIOMetrics.driveRead, instance, count: read),
                DemoSeries(DiskIOMetrics.driveWrite, instance, count: written),
            ]
        }
        return DemoSourceVitals(
            id: DiskIOFacts.source,
            capabilities: SourceCapabilities(coverage: exact(DiskIOMetrics.all)),
            facts: DiskIOFacts(drives: all.map(\.drive)),
            series: series
        )
    }
}
