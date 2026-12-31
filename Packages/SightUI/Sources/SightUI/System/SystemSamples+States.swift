// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG
    /// F7's states: empty, loading, unavailable, very little and offline.
    extension SystemSamples {
        /// F7, empty: a few seconds of readings, no top users yet, and the sentence.
        static var collecting: SystemOverview {
            func few(_ curve: Curve, _ unit: VitalUnit, value: Double) -> SystemMetricLine {
                let window = ChartRange.lastHour.window(endingAt: now)
                // Five minutes of readings, one every five seconds, ending at the value now.
                let points = (0 ... 60).map { step -> VitalPoint in
                    let time = now.addingTimeInterval(Double(step - 60) * 5)
                    let share = time.timeIntervalSince(window.start) / window.duration
                    let reading = curve.height(at: share, range: .lastHour) * curve.top(endingAt: value)
                    return VitalPoint(time: time, reading: .known(reading))
                }
                let series = VitalSeries(readInterval: 5, points: points)
                return SystemMetricLine(VitalMetric(unit: unit, availability: .available, series: series))
            }
            return SystemOverview(
                now: now,
                range: .lastHour,
                cpu: SystemCPUPanel(
                    usage: few(cpuCurve, .fraction, value: 0.23),
                    load: recent(.load, 2.41),
                    users: .unknown(.notReported)
                ),
                memory: SystemMemoryPanel(
                    usage: few(memoryCurve, .fraction, value: 0.61),
                    installed: .known(Int64(24 * gigabyte)),
                    pressure: .notReadYet,
                    users: .unknown(.notReported)
                ),
                network: SystemNetworkPanel(
                    received: few(receivedCurve, .bytesPerSecond, value: 4_200_000),
                    sent: few(sentCurve, .bytesPerSecond, value: 310_000)
                ),
                disk: SystemDiskPanel(
                    free: recent(.bytes, 412_000_000_000),
                    total: .known(994_000_000_000),
                    read: few(readCurve, .bytesPerSecond, value: 18_000_000),
                    write: few(writeCurve, .bytesPerSecond, value: 6_000_000),
                    users: .unknown(.notReported)
                ),
                battery: SystemBatteryPanel(
                    charge: few(batteryCurve, .fraction, value: 0.78),
                    timeLine: .timeLeft(.unknown(.notReported)),
                    users: .unknown(.notReported)
                ),
                sensors: SystemSensorsPanel(
                    hottest: few(hottestCurve, .celsius, value: 58),
                    ssd: recent(.celsius, 41),
                    battery: recent(.celsius, 33),
                    otherSensors: recent(.celsius, 58),
                    fans: .notReadYet,
                    power: nil
                ),
                gpu: SystemGPUPanel(usage: few(gpuCurve, .fraction, value: 0.12)),
                topUsers: .unknown(.notReported),
                isCollecting: true
            )
        }

        /// F7, loading: no source has answered yet, so every panel is skeletons at its final size.
        static var loading: SystemOverview {
            SystemOverview(
                now: now,
                range: .lastHour,
                cpu: SystemCPUPanel(
                    usage: .notAnswered(.fraction),
                    load: VitalMetric(unit: .load, availability: .notAnsweredYet, series: .empty),
                    users: .unknown(.notReported)
                ),
                memory: SystemMemoryPanel(
                    usage: .notAnswered(.fraction),
                    installed: .unknown(.notReported),
                    pressure: .notReadYet,
                    users: .unknown(.notReported)
                ),
                network: SystemNetworkPanel(
                    received: .notAnswered(.bytesPerSecond),
                    sent: .notAnswered(.bytesPerSecond)
                ),
                disk: SystemDiskPanel(
                    free: VitalMetric(unit: .bytes, availability: .notAnsweredYet, series: .empty),
                    total: .unknown(.notReported),
                    read: .notAnswered(.bytesPerSecond),
                    write: .notAnswered(.bytesPerSecond),
                    users: .unknown(.notReported)
                ),
                battery: SystemBatteryPanel(
                    charge: .notAnswered(.fraction),
                    timeLine: .none,
                    users: .unknown(.notReported)
                ),
                sensors: SystemSensorsPanel(
                    hottest: .notAnswered(.celsius),
                    ssd: SystemMetricLine.notAnswered(.celsius).now,
                    battery: SystemMetricLine.notAnswered(.celsius).now,
                    otherSensors: SystemMetricLine.notAnswered(.celsius).now,
                    fans: .notReadYet,
                    power: nil
                ),
                gpu: SystemGPUPanel(usage: .notAnswered(.fraction)),
                topUsers: .unknown(.notReported)
            )
        }

        /// F7, unavailable: the battery's source cannot read on this version of macOS, the disk's per-process figures
        /// and the fans' speed cannot be read, and protection is off. Nor can the GPU be read, so it has no panel.
        static var unavailable: SystemOverview {
            let calm = overview()
            return SystemOverview(
                now: now,
                range: .lastHour,
                cpu: calm.cpu,
                memory: calm.memory,
                network: calm.network,
                disk: calm.disk.map {
                    SystemDiskPanel(
                        free: $0.free,
                        total: $0.total,
                        read: $0.read,
                        write: $0.write,
                        users: .unknown(.notCovered)
                    )
                },
                battery: SystemBatteryPanel(
                    charge: SystemMetricLine(VitalMetric(
                        unit: .fraction,
                        availability: .unavailable(.notSupportedBySystem),
                        series: .empty
                    )),
                    timeLine: .none,
                    users: .known(powerUsers)
                ),
                sensors: sensors(fans: .notReported),
                gpu: SystemGPUPanel(usage: SystemMetricLine(unavailable(.fraction, .notSupportedBySystem))),
                topUsers: calm.topUsers,
                notices: [.protectionOff]
            )
        }

        /// F7, very little: a desktop Mac with one volume and no battery, and nothing busy: four panels and one app.
        static var veryLittle: SystemOverview {
            let quiet = Curve(
                frame: [(0, 36), (40, 35), (80, 36), (120, 34), (160, 36), (200, 35), (276, 36)],
                band: 0.03 ... 0.08,
                seed: 0.2
            )
            let level = Curve(frame: [(0, 25), (138, 25), (276, 24.8)], band: 0.37 ... 0.39, seed: 1.1)
            let idle = Curve(
                frame: [(0, 54), (60, 53), (120, 54), (180, 52), (276, 54)],
                band: 0.01 ... 0.05,
                seed: 2.2
            )
            let idler = Curve(
                frame: [(0, 55), (70, 54.5), (130, 55), (200, 54), (276, 55)],
                band: 0.01 ... 0.03,
                seed: 3.3
            )
            let range = ChartRange.lastHour
            return SystemOverview(
                now: now,
                range: range,
                cpu: SystemCPUPanel(
                    usage: line(quiet, .fraction, value: 0.04, range: range),
                    load: recent(.load, 0.62),
                    users: .known(SystemUserList(measure: .cpu, rows: [user("macOS", 0.03, id: .macOS)]))
                ),
                memory: SystemMemoryPanel(
                    usage: line(level, .fraction, value: 0.38, range: range),
                    installed: .known(Int64(16 * gigabyte)),
                    pressure: .normal,
                    users: .known(SystemUserList(measure: .memory, rows: [user("macOS", 4.1 * gigabyte, id: .macOS)]))
                ),
                network: SystemNetworkPanel(
                    received: line(idle, .bytesPerSecond, value: 12000, range: range),
                    sent: line(idler, .bytesPerSecond, value: 3000, range: range)
                ),
                disk: SystemDiskPanel(
                    free: recent(.bytes, 188_000_000_000),
                    total: .known(256_000_000_000),
                    read: line(idle, .bytesPerSecond, value: 40000, range: range),
                    write: line(idler, .bytesPerSecond, value: 20000, range: range),
                    users: .known(SystemUserList(measure: .disk, rows: [user("macOS", 60000, id: .macOS)]))
                ),
                battery: nil,
                topUsers: .known(SystemTopUsers(
                    rows: [row("macOS", id: .macOS, processes: 212, cpu: 0.03, memory: 4.1 * gigabyte, power: 0.2)],
                    moreApps: 0,
                    scope: .yourProcesses,
                    notReadable: 214
                ))
            )
        }

        /// F7, offline: the Mac has no connection since 10:01. Vitals keep running; only the network panel changes.
        static var offline: SystemOverview {
            let calm = overview()
            let cut = now.addingTimeInterval(-60)
            func stopped(_ line: SystemMetricLine) -> SystemMetricLine {
                let points = line.history.points.filter { $0.time < cut }
                    + [
                        VitalPoint(time: cut, reading: .known(0)),
                        VitalPoint(time: now.addingTimeInterval(-1), reading: .known(0)),
                    ]
                return SystemMetricLine(
                    now: recent(.bytesPerSecond, 0),
                    history: VitalSeries(readInterval: line.history.readInterval, points: points)
                )
            }
            return SystemOverview(
                now: now,
                range: .lastHour,
                cpu: calm.cpu,
                memory: calm.memory,
                network: calm.network
                    .map { SystemNetworkPanel(received: stopped($0.received), sent: stopped($0.sent)) },
                disk: calm.disk,
                battery: calm.battery,
                sensors: calm.sensors,
                gpu: calm.gpu,
                topUsers: calm.topUsers,
                notices: [.offline(since: cut)]
            )
        }
    }
#endif
