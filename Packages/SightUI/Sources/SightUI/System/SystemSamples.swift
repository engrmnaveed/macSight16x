// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG
    /// Sample data for previews and tests of the System overview (B16, F7).
    ///
    /// The values now are the copy guide's sample vitals (§8): CPU 23% with a load of 2.41, memory 61% of 24 GB at
    /// normal pressure, network ↓ 4.2 MB/s ↑ 310 KB/s, disk 412 GB free of 994 GB reading 18 MB/s and writing 6.0 MB/s,
    /// battery 78% with 5 h 12 min left. The last hour follows the shape of each frame's polyline and ends at the
    /// value now; the longer ranges follow a made-up daily wave with one overnight stretch in which nothing was read.
    /// The apps are the copy guide's; the processes, their figures and the counts are made up. Illustrative only,
    /// never a measurement.
    enum SystemSamples {
        /// The sample day's "now" (copy guide §8).
        static let now = GlanceSamples.now

        static let gigabyte = 1_073_741_824.0

        /// The overnight stretch in which nothing was read, as clock times before now: 1:10 AM to 6:55 AM.
        static let overnight = DateInterval(
            start: now.addingTimeInterval(-(8 * 3600 + 52 * 60)),
            end: now.addingTimeInterval(-(3 * 3600 + 7 * 60))
        )

        // MARK: Series

        /// The seconds between points of a chart's series over a range: the sampler's five seconds for the hour, the
        /// store's minutes for a day and its quarter hours for longer.
        static func step(_ range: ChartRange) -> TimeInterval {
            switch range {
            case .lastHour: 5
            case .last24Hours: 60
            case .last7Days, .last30Days: 900
            }
        }

        /// A chart's series over a range: one point every `step`, a value at each from the curve, scaled by `top`; none
        /// in the overnight stretch of a range longer than the hour, with an unknown point in its middle so the line
        /// breaks there. `since` leaves out the points before it: a record that begins inside the range.
        static func history(
            _ curve: Curve,
            top: Double,
            range: ChartRange,
            since: Date? = nil,
            spanning seconds: TimeInterval? = nil
        ) -> VitalSeries {
            let window = range.window(endingAt: now)
            let interval = step(range)
            let count = Int((seconds ?? window.duration) / interval)
            var points: [VitalPoint] = []
            for index in 0 ... count {
                let time = now.addingTimeInterval(-Double(count - index) * interval)
                if let since, time < since {
                    continue
                }
                let share = max(time.timeIntervalSince(window.start), 0) / window.duration
                if range != .lastHour, overnight.contains(time) {
                    let middle = overnight.start.addingTimeInterval(overnight.duration / 2)
                    if abs(time.timeIntervalSince(middle)) < interval / 2 {
                        points.append(VitalPoint(time: time, reading: .unknown(.notReported)))
                    }
                    continue
                }
                points.append(VitalPoint(time: time, reading: .known(curve.height(at: share, range: range) * top)))
            }
            return VitalSeries(readInterval: range == .lastHour ? interval : nil, points: points)
        }

        /// The sampler's own readings: the last minute, one a second, ending at a value.
        static func recent(_ unit: VitalUnit, _ value: Double) -> VitalMetric {
            VitalMetric(unit: unit, availability: .available, series: VitalSeries(
                readInterval: 1,
                points: (0 ... 60).map { VitalPoint(
                    time: now.addingTimeInterval(Double($0 - 61)),
                    reading: .known(value)
                ) }
            ))
        }

        /// A line from a curve: the sampler's value now, and the range's series, scaled so that it ends at the value
        /// now.
        static func line(_ curve: Curve, _ unit: VitalUnit, value: Double, range: ChartRange) -> SystemMetricLine {
            SystemMetricLine(
                now: recent(unit, value),
                history: history(curve, top: curve.top(endingAt: value), range: range),
                note: note(range)
            )
        }

        /// What every chart says over a range: nothing for an hour, the overnight break for longer.
        static func note(_ range: ChartRange) -> ChartNote {
            range == .lastHour ? .none : ChartNote(breaks: [overnight])
        }

        // MARK: Apps

        static func name(_ text: String) -> Observed<ObservedString> {
            .known(ObservedString(text))
        }

        static func key(_ pid: Int32) -> ProcessKey {
            ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000 + Int64(pid))
        }

        static func app(_ text: String) -> ProcessList.RowID {
            .app(ObservedString("/Applications/\(text).app"))
        }

        static func user(_ text: String, _ figure: Double, id: ProcessList.RowID? = nil) -> SystemPanelUser {
            SystemPanelUser(id: id ?? app(text), name: name(text), figure: .known(figure))
        }

        static let cpuUsers = SystemUserList(
            measure: .cpu,
            rows: [user("Claude Code", 0.09), user("Xcode", 0.05), user("Cursor", 0.04)]
        )
        static let memoryUsers = SystemUserList(
            measure: .memory,
            rows: [
                user("Xcode", 3.2 * gigabyte), user("Claude Code", 1.4 * gigabyte), user("Cursor", 1.2 * gigabyte),
            ]
        )
        static let diskUsers = SystemUserList(
            measure: .disk,
            rows: [user("Xcode", 11_000_000), user("Claude Code", 7_200_000), user("Safari", 3_800_000)]
        )
        static let powerUsers = SystemUserList(
            measure: .power,
            rows: [user("Claude Code", 2.4), user("Xcode", 1.4), user("Cursor", 1.1)]
        )

        static func process(_ pid: Int32, _ text: String, cpu: Double, memory: Double, power: Double)
            -> SystemProcess
        {
            SystemProcess(
                id: key(pid),
                name: name(text),
                cpu: .known(cpu),
                memory: .known(memory),
                power: .known(power)
            )
        }

        static func row(
            _ text: String,
            id: ProcessList.RowID? = nil,
            processes: Int,
            cpu: Double,
            memory: Double,
            power: Double,
            members: [SystemProcess] = [],
            more: Int = 0
        ) -> SystemTableRow {
            SystemTableRow(
                id: id ?? app(text),
                name: name(text),
                processCount: processes,
                cpu: .known(cpu),
                memory: .known(memory),
                power: .known(power),
                members: members,
                moreMembers: more
            )
        }

        /// The frame's table: Claude Code, Xcode, Cursor, macOS and Slack, with the processes of Claude Code (F7's
        /// pids) and Xcode behind them, and 33 more apps.
        static let table = SystemTopUsers(
            rows: [
                row("Claude Code", processes: 4, cpu: 0.09, memory: 1.4 * gigabyte, power: 2.4, members: [
                    process(47102, "node", cpu: 0.061, memory: 820_000_000, power: 1.6),
                    process(47388, "node (npm)", cpu: 0.018, memory: 310_000_000, power: 0.5),
                    process(47533, "node (npx)", cpu: 0.002, memory: 96_000_000, power: 0.1),
                    process(47240, "git", cpu: 0.007, memory: 24_000_000, power: 0.2),
                ]),
                row("Xcode", processes: 6, cpu: 0.05, memory: 3.2 * gigabyte, power: 1.4, members: [
                    process(712, "Xcode", cpu: 0.031, memory: 2.1 * gigabyte, power: 0.9),
                    process(744, "SourceKitService", cpu: 0.011, memory: 671_088_640, power: 0.3),
                    process(1903, "swift-frontend", cpu: 0.005, memory: 325_058_560, power: 0.1),
                    process(760, "XCBBuildService", cpu: 0.002, memory: 157_286_400, power: 0.1),
                ], more: 2),
                row("Cursor", processes: 9, cpu: 0.04, memory: 1.2 * gigabyte, power: 1.1),
                row("macOS", id: .macOS, processes: 212, cpu: 0.03, memory: 2.1 * gigabyte, power: 0.7),
                row("Slack", processes: 5, cpu: 0.01, memory: 640_000_000, power: 0.3),
            ],
            moreApps: 33,
            scope: .yourProcesses,
            notReadable: 214
        )

        /// The apps of the table that start open: Claude Code and Xcode.
        static let tableOpen: Set<ProcessList.RowID> = [app("Claude Code"), app("Xcode")]

        // MARK: The overview

        /// The calm overview over a range: all seven panels at the copy guide's values, and the table.
        static func overview(_ range: ChartRange = .lastHour) -> SystemOverview {
            SystemOverview(
                now: now,
                range: range,
                cpu: SystemCPUPanel(
                    usage: line(cpuCurve, .fraction, value: 0.23, range: range),
                    load: recent(.load, 2.41),
                    users: .known(cpuUsers)
                ),
                memory: SystemMemoryPanel(
                    usage: line(memoryCurve, .fraction, value: 0.61, range: range),
                    installed: .known(Int64(24 * gigabyte)),
                    pressure: .normal,
                    users: .known(memoryUsers)
                ),
                network: SystemNetworkPanel(
                    received: line(receivedCurve, .bytesPerSecond, value: 4_200_000, range: range),
                    sent: line(sentCurve, .bytesPerSecond, value: 310_000, range: range)
                ),
                disk: SystemDiskPanel(
                    free: recent(.bytes, 412_000_000_000),
                    total: .known(994_000_000_000),
                    read: line(readCurve, .bytesPerSecond, value: 18_000_000, range: range),
                    write: line(writeCurve, .bytesPerSecond, value: 6_000_000, range: range),
                    users: .known(diskUsers)
                ),
                battery: SystemBatteryPanel(
                    charge: line(batteryCurve, .fraction, value: 0.78, range: range),
                    timeLine: .timeLeft(.known(5 * 3600 + 12 * 60)),
                    users: .known(powerUsers)
                ),
                sensors: sensors(range),
                gpu: gpu(range),
                topUsers: .known(table)
            )
        }
    }
#endif
