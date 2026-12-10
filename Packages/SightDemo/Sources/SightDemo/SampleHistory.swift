// SPDX-License-Identifier: Apache-2.0

/// How the sample Mac's vitals moved in the weeks before the sample hour, for `VitalsHistoryProvider` (M1-19's second
/// part): thirty days of the same Apple silicon laptop, as shapes (`HistoryShape`) of the hour's own curves.
///
/// Rules the shapes keep:
/// - **Each shape is 1 where the hour begins** (09:02), so a figure meets the hour without a step, and every figure
///   that is worked out from curves (a total, a core's share, the memory that is left over) keeps its relations.
/// - **A working day has a rhythm**: quiet in the small hours, a ramp from about eight, busy through the morning and
///   the afternoon with a dip at midday, and quiet again from the evening. Saturday and Sunday are quieter, except for
///   the network, which streams more. Each day is a little busier or quieter than the next by a fixed share.
/// - **Traffic comes in bursts**: about one stretch of five minutes in six or seven carries a burst on top of the
///   rhythm, as a download or a build does.
/// - **Free space shrinks as the weeks pass**, with one large install and one clean-up.
/// - Everything is made up: it is not a measurement of any Mac. Nothing is random: each shape has a fixed seed.
enum SampleHistory {
    /// The busy hours of a working day, for the processor and the work it makes. 1 at 09:02, where the hour begins.
    static let workingDay: [(Int, Double)] = [
        (SampleDay.at(0, 0), 0.55), (SampleDay.at(3, 0), 0.40), (SampleDay.at(6, 30), 0.45),
        (SampleDay.at(8, 0), 0.75), (SampleDay.at(9, 2), 1.0), (SampleDay.at(10, 30), 1.8),
        (SampleDay.at(12, 0), 1.4), (SampleDay.at(13, 0), 1.0), (SampleDay.at(15, 0), 1.9),
        (SampleDay.at(17, 30), 1.3), (SampleDay.at(19, 0), 0.9), (SampleDay.at(21, 0), 0.8),
        (SampleDay.at(23, 0), 0.65), (SampleDay.at(24, 0), 0.55),
    ]

    /// The processor's user and kernel time, and the load averages that follow them.
    static let processor = HistoryShape(
        seed: 9001,
        daily: workingDay,
        weekend: 0.55,
        dayVariation: 0.25,
        burst: .init(chance: 0.12, size: 1.2)
    )

    /// The load averages: the processor's rhythm without its bursts, which the longer averages would smooth out.
    static let load = HistoryShape(seed: 9001, daily: workingDay, weekend: 0.55, dayVariation: 0.25)

    /// Memory in use and the apps' part of it: it grows through the day as apps are opened, and is a little lower at
    /// the weekend.
    static let memoryInUse = HistoryShape(
        seed: 9002,
        daily: [
            (SampleDay.at(0, 0), 0.97), (SampleDay.at(6, 0), 0.96), (SampleDay.at(9, 2), 1.0),
            (SampleDay.at(12, 0), 1.07), (SampleDay.at(15, 0), 1.10), (SampleDay.at(18, 0), 1.06),
            (SampleDay.at(22, 0), 1.0), (SampleDay.at(24, 0), 0.97),
        ],
        weekend: 0.93,
        dayVariation: 0.05
    )

    /// Compressed memory: it follows the apps' use, less steeply.
    static let memoryCompressed = HistoryShape(
        seed: 9002,
        daily: [
            (SampleDay.at(0, 0), 0.96), (SampleDay.at(9, 2), 1.0), (SampleDay.at(15, 0), 1.20),
            (SampleDay.at(24, 0), 0.96),
        ],
        weekend: 0.9,
        dayVariation: 0.08
    )

    /// Free memory: the other side of the apps' use, a little more of it at night.
    static let memoryFree = HistoryShape(
        seed: 9003,
        daily: [
            (SampleDay.at(0, 0), 1.10), (SampleDay.at(9, 2), 1.0), (SampleDay.at(15, 0), 0.80),
            (SampleDay.at(18, 0), 0.90), (SampleDay.at(22, 0), 1.0), (SampleDay.at(24, 0), 1.10),
        ],
        weekend: 1.1,
        dayVariation: 0.10
    )

    /// The busy hours of the network: more in the evening, and streaming at the weekend.
    static let evenings: [(Int, Double)] = [
        (SampleDay.at(0, 0), 0.5), (SampleDay.at(3, 0), 1.2), (SampleDay.at(5, 0), 0.5), (SampleDay.at(8, 0), 0.8),
        (SampleDay.at(9, 2), 1.0), (SampleDay.at(12, 0), 1.5), (SampleDay.at(15, 0), 1.7),
        (SampleDay.at(18, 0), 1.3), (SampleDay.at(21, 0), 2.0), (SampleDay.at(23, 0), 1.0),
        (SampleDay.at(24, 0), 0.5),
    ]

    /// Bytes received over Wi-Fi, and sent: downloads and uploads in bursts.
    static let received = HistoryShape(
        seed: 9004,
        daily: evenings,
        weekend: 1.2,
        dayVariation: 0.35,
        burst: .init(chance: 0.16, size: 58)
    )
    static let sent = HistoryShape(
        seed: 9005,
        daily: evenings,
        weekend: 0.9,
        dayVariation: 0.35,
        burst: .init(chance: 0.2, size: 125)
    )

    /// Traffic over loopback: a local database, used while its person works and barely at all otherwise.
    static let loopback = HistoryShape(
        seed: 9006,
        daily: [
            (SampleDay.at(0, 0), 0.3), (SampleDay.at(6, 0), 0.3), (SampleDay.at(8, 0), 0.6),
            (SampleDay.at(9, 2), 1.0), (SampleDay.at(12, 0), 0.9), (SampleDay.at(15, 0), 1.0),
            (SampleDay.at(18, 0), 0.7), (SampleDay.at(21, 0), 0.4), (SampleDay.at(24, 0), 0.3),
        ],
        weekend: 0.6,
        dayVariation: 0.10
    )

    /// Bytes read from and written to the internal drive: builds and installs in bursts.
    static let driveRead = HistoryShape(
        seed: 9007,
        daily: workingDay,
        weekend: 0.6,
        dayVariation: 0.30,
        burst: .init(chance: 0.18, size: 45)
    )
    static let driveWrite = HistoryShape(
        seed: 9008,
        daily: workingDay,
        weekend: 0.6,
        dayVariation: 0.30,
        burst: .init(chance: 0.2, size: 140)
    )

    /// The startup volume's free space, relative to now: it shrinks by about 0.9 GB a day, fell by 21 GB when a large
    /// install ran 14 days ago, and gained 6 GB when a cache was cleared 5 days ago.
    static let freeSpace = HistoryShape(
        seed: 9009,
        trend: [(0, 1.0), (5, 1.0109), (5.1, 0.9964), (14, 1.0159), (14.1, 1.0667), (31, 1.1037)]
    )
}
