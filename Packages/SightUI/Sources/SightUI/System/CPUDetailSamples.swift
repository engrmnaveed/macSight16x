// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG
    /// Sample data for previews and tests of the CPU detail (B17).
    ///
    /// The values now are the copy guide's sample vitals (§8) as B17 draws them: CPU 23% of 12 cores, user 17%, system
    /// 6%, load averages 2.41, 2.18 and 1.96, up for 6 days, and the cores from 44% down to 6%. The last hour follows
    /// the shape of the frame's two polylines, moved so that the peak, 71% (user and system together), falls at 9:14,
    /// where the frame's caption has it; the longer ranges follow `SystemSamples`' made-up daily wave with its one
    /// overnight stretch in which nothing was read. The apps are the overview's. Illustrative only, never a
    /// measurement.
    enum CPUDetailSamples {
        /// The sample day's "now" (copy guide §8): 10:02 AM.
        static let now = SystemSamples.now

        typealias Curve = SystemSamples.Curve

        /// B17's polylines are 860 wide and 96 tall; the sample curves are 276 by 56.
        static func curve(_ points: [(Double, Double)], band: ClosedRange<Double>, seed: Double) -> Curve {
            Curve(frame: points.map { ($0.0 * 276 / 860, $0.1 * 56 / 96) }, band: band, seed: seed)
        }

        /// User time: the frame's line with its rise at 9:14 (x = 172 of 860 is 12 minutes into the hour).
        static let userCurve = curve(
            [
                (0, 80), (40, 78), (80, 82), (120, 76), (160, 70), (172, 39), (186, 41), (210, 72), (270, 78),
                (320, 74), (360, 80), (400, 70), (440, 76), (480, 66), (520, 78), (560, 74), (600, 80), (640, 72),
                (680, 78), (720, 76), (760, 80), (800, 78), (830, 80), (860, 79.7),
            ],
            band: 0.06 ... 0.5,
            seed: 0.7
        )

        /// System time: the frame's low line with its small rise at the same moment.
        static let systemCurve = curve(
            [
                (0, 91), (80, 90), (160, 88), (172, 84.5), (186, 85), (210, 90), (320, 90), (400, 89), (480, 88),
                (560, 90), (640, 89), (720, 90), (800, 90), (860, 90.2),
            ],
            band: 0.02 ... 0.12,
            seed: 2.4
        )

        /// A quiet Mac's lines (F7, very little).
        static let quietUserCurve = curve(
            [(0, 90), (120, 89), (260, 91), (400, 90), (560, 89), (700, 91), (860, 90)],
            band: 0.01 ... 0.06,
            seed: 1.3
        )
        static let quietSystemCurve = curve(
            [(0, 94), (200, 93.5), (400, 94), (600, 93.6), (860, 94)],
            band: 0.005 ... 0.02,
            seed: 3.1
        )

        // MARK: Lines

        /// The sum of a user line and a system line, at the times they share: usage. A time at which either is
        /// unknown is unknown.
        static func usage(
            user: SystemMetricLine,
            system: SystemMetricLine,
            value: Double,
            range: ChartRange
        ) -> SystemMetricLine {
            let points = zip(user.history.points, system.history.points).map { first, second in
                if case let .known(one) = first.reading, case let .known(other) = second.reading {
                    VitalPoint(time: first.time, reading: .known(one + other))
                } else {
                    VitalPoint(time: first.time, reading: .unknown(.notReported))
                }
            }
            return SystemMetricLine(
                now: SystemSamples.recent(.fraction, value),
                history: VitalSeries(readInterval: user.history.readInterval, points: points),
                note: SystemSamples.note(range)
            )
        }

        // MARK: Cores and loads

        /// The frame's twelve cores, from 44% down to 6%.
        static let frameCores = [0.44, 0.38, 0.35, 0.31, 0.29, 0.27, 0.24, 0.20, 0.12, 0.10, 0.08, 0.06]

        /// A core's metric: its share, read every second.
        static func core(_ share: Double) -> VitalMetric {
            SystemSamples.recent(.fraction, share)
        }

        /// A core with no reading now: its source answered and gave nothing yet.
        static let silentCore = VitalMetric(unit: .fraction, availability: .available, series: .empty)

        static let loads = [2.41, 2.18, 1.96].map { SystemSamples.recent(.load, $0) }

        /// Up for 6 days and 4 hours (B17: "6 days 4 h"; copy guide §7 writes "6 days").
        static let bootTime = Date(timeIntervalSince1970: now.timeIntervalSince1970 - (6 * 86400 + 4 * 3600))

        // MARK: The detail

        /// The calm detail over a range: the frame's values and the table of the overview.
        static func detail(_ range: ChartRange = .lastHour) -> CPUDetail {
            let user = SystemSamples.line(userCurve, .fraction, value: 0.17, range: range)
            let system = SystemSamples.line(systemCurve, .fraction, value: 0.06, range: range)
            return CPUDetail(
                now: now,
                range: range,
                usage: usage(user: user, system: system, value: 0.23, range: range),
                user: user,
                system: system,
                cores: frameCores.map(core),
                loadAverages: loads,
                coreCount: .known(12),
                bootTime: .known(bootTime),
                topUsers: .known(SystemSamples.table)
            )
        }

        // MARK: States (F7)

        /// F7, empty: five minutes of readings and no top users yet, and the sentence.
        static var collecting: CPUDetail {
            func few(_ curve: Curve, value: Double) -> SystemMetricLine {
                let window = ChartRange.lastHour.window(endingAt: now)
                let points = (0 ... 60).map { step -> VitalPoint in
                    let time = now.addingTimeInterval(Double(step - 60) * 5)
                    let share = time.timeIntervalSince(window.start) / window.duration
                    return VitalPoint(
                        time: time,
                        reading: .known(curve.height(at: share, range: .lastHour) * curve.top(endingAt: value))
                    )
                }
                // The record begins five minutes ago.
                return SystemMetricLine(
                    VitalMetric(
                        unit: .fraction,
                        availability: .available,
                        series: VitalSeries(readInterval: 5, points: points)
                    ),
                    note: ChartNote(recordedSince: now.addingTimeInterval(-300))
                )
            }
            let user = few(userCurve, value: 0.17)
            let system = few(systemCurve, value: 0.06)
            let summed = usage(user: user, system: system, value: 0.23, range: .lastHour)
            return CPUDetail(
                now: now,
                range: .lastHour,
                usage: SystemMetricLine(
                    now: summed.now,
                    history: summed.history,
                    note: ChartNote(recordedSince: now.addingTimeInterval(-300))
                ),
                user: user,
                system: system,
                cores: frameCores.map(core),
                loadAverages: loads,
                coreCount: .known(12),
                bootTime: .known(bootTime),
                topUsers: .unknown(.notReported),
                isCollecting: true
            )
        }

        /// F7, loading: no source has answered yet, so the numbers, the cores, the chart and the table are skeletons
        /// at their final size.
        static var loading: CPUDetail {
            CPUDetail(
                now: now,
                range: .lastHour,
                usage: .notAnswered(.fraction),
                user: .notAnswered(.fraction),
                system: .notAnswered(.fraction),
                cores: [],
                loadAverages: (0 ..< 3).map { _ in VitalMetric(
                    unit: .load,
                    availability: .notAnsweredYet,
                    series: .empty
                ) },
                coreCount: .unknown(.notReported),
                bootTime: .unknown(.notReported),
                topUsers: .unknown(.notReported)
            )
        }

        /// F7, unavailable: this version of macOS does not give CPU time, and the per-process figures cannot be read.
        /// What can still be shown is: the uptime.
        static var unavailable: CPUDetail {
            func gone() -> SystemMetricLine {
                SystemMetricLine(VitalMetric(
                    unit: .fraction,
                    availability: .unavailable(.notSupportedBySystem),
                    series: .empty
                ))
            }
            return CPUDetail(
                now: now,
                range: .lastHour,
                usage: gone(),
                user: gone(),
                system: gone(),
                cores: [],
                loadAverages: (0 ..< 3).map { _ in
                    VitalMetric(unit: .load, availability: .unavailable(.notSupportedBySystem), series: .empty)
                },
                coreCount: .unknown(.notReported),
                bootTime: .known(bootTime),
                topUsers: .unknown(.notCovered)
            )
        }

        /// F7, very little: a quiet desktop Mac with eight cores and one app.
        static var veryLittle: CPUDetail {
            let user = SystemSamples.line(quietUserCurve, .fraction, value: 0.03, range: .lastHour)
            let system = SystemSamples.line(quietSystemCurve, .fraction, value: 0.01, range: .lastHour)
            return CPUDetail(
                now: now,
                range: .lastHour,
                usage: usage(user: user, system: system, value: 0.04, range: .lastHour),
                user: user,
                system: system,
                cores: [0.07, 0.05, 0.04, 0.04, 0.03, 0.02, 0.02, 0.01].map(core),
                loadAverages: [0.62, 0.55, 0.51].map { SystemSamples.recent(.load, $0) },
                coreCount: .known(8),
                bootTime: .known(bootTime),
                topUsers: .known(SystemTopUsers(
                    rows: [SystemSamples.row(
                        "macOS",
                        id: .macOS,
                        processes: 212,
                        cpu: 0.03,
                        memory: 4.1 * SystemSamples.gigabyte,
                        power: 0.2
                    )],
                    moreApps: 0,
                    scope: .yourProcesses,
                    notReadable: 214
                ))
            )
        }

        /// F7, very much: a 32-core Mac, one of whose cores has no reading yet, and the table of the overview.
        static var veryMuch: CPUDetail {
            let calm = detail()
            let shares = (0 ..< 32).map { index in
                0.55 - 0.45 * Double(index) / 31 + (index.isMultiple(of: 3) ? 0.04 : -0.02)
            }
            var cores = shares.map(core)
            cores[6] = silentCore
            return CPUDetail(
                now: now,
                range: .lastHour,
                usage: calm.usage,
                user: calm.user,
                system: calm.system,
                cores: cores,
                loadAverages: [14.2, 11.8, 9.6].map { SystemSamples.recent(.load, $0) },
                coreCount: .known(32),
                bootTime: .known(bootTime.addingTimeInterval(-40 * 86400)),
                topUsers: calm.topUsers
            )
        }
    }
#endif
