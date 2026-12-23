// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG
    /// The Sensors and GPU panels at the frame's values (B16): 58 °C, an SSD at 41 and a battery at 33, and a GPU at
    /// 12%. The other figures are made up: two fans, since the frame's 1,450 rpm is below the slowest a fan turned on
    /// the one Mac measured, and three powers.
    extension SystemSamples {
        static let hottestCurve = Curve(
            frame: [
                (0, 30), (31, 28), (61, 32), (92, 24), (123, 26), (153, 20), (184, 25), (215, 22), (245, 26), (276, 24),
            ],
            band: 0.35 ... 0.7,
            seed: 3.7
        )
        static let gpuCurve = Curve(
            frame: [
                (0, 50), (31, 49), (61, 46), (92, 50), (123, 44), (153, 48), (184, 50), (215, 47), (245, 49),
                (276, 49.3),
            ],
            band: 0.02 ... 0.4,
            seed: 7.1
        )

        /// Two fans at a speed.
        static func fans(_ speeds: Double...) -> SystemFans {
            .speeds(speeds.map { recent(.revolutions, $0) })
        }

        /// A metric whose source cannot read it.
        static func unavailable(_ unit: VitalUnit, _ reason: VitalUnavailableReason? = nil) -> VitalMetric {
            VitalMetric(unit: unit, availability: .unavailable(reason), series: .empty)
        }

        static let partPower = partPower(over: 30)

        /// The three powers, with less than the whole half minute read so far.
        static func partPower(over seconds: TimeInterval) -> SystemPartPower {
            SystemPartPower(
                averagedOver: seconds,
                atMost: 30,
                processor: recent(.watts, 6.1),
                memory: recent(.watts, 1.2),
                neuralEngine: recent(.watts, 0)
            )
        }

        /// The hottest sensor over a range. Temperatures are read only while a view shows them, so a longer range has
        /// the last hour and nothing older.
        static func hottestLine(_ range: ChartRange = .lastHour) -> SystemMetricLine {
            let hour = now.addingTimeInterval(-3600)
            let metric = recent(.celsius, 58)
            guard range != .lastHour else { return line(hottestCurve, .celsius, value: 58, range: range) }
            let series = history(hottestCurve, top: hottestCurve.top(endingAt: 58), range: range, since: hour)
            return SystemMetricLine(now: metric, history: series, note: ChartNote(recordedSince: hour))
        }

        /// The Sensors panel at the frame's values, or with other fans or no power.
        static func sensors(
            _ range: ChartRange = .lastHour,
            fans: SystemFans = fans(2350, 2330),
            power: SystemPartPower? = partPower
        ) -> SystemSensorsPanel {
            SystemSensorsPanel(
                hottest: hottestLine(range),
                ssd: recent(.celsius, 41),
                battery: recent(.celsius, 33),
                otherSensors: recent(.celsius, 58),
                fans: fans,
                power: power
            )
        }

        /// The Sensors panel with something that cannot be read, or fans that stand still
        /// (`SystemPreviewContent.sensorsStates()` says which is which).
        static var sensorsStates: [SystemSensorsPanel] {
            let none = unavailable(.celsius)
            return [
                sensors(fans: fans(0, 0)),
                sensors(fans: .noFans),
                sensors(fans: .notReported),
                SystemSensorsPanel(
                    hottest: hottestLine(), ssd: none, battery: recent(.celsius, 33),
                    otherSensors: recent(.celsius, 58), fans: fans(1450), power: partPower
                ),
                SystemSensorsPanel(
                    hottest: SystemMetricLine(none), ssd: recent(.celsius, 41), battery: recent(.celsius, 33),
                    otherSensors: none, fans: fans(2350, 2330), power: partPower
                ),
                SystemSensorsPanel(
                    hottest: SystemMetricLine(none), ssd: none, battery: none, otherSensors: none,
                    fans: fans(2350, 2330), power: partPower
                ),
            ]
        }

        static func gpu(_ range: ChartRange = .lastHour) -> SystemGPUPanel {
            SystemGPUPanel(usage: line(gpuCurve, .fraction, value: 0.12, range: range))
        }

        /// The calm overview with another Sensors panel or none, and with the GPU panel or without it: a Mac on which
        /// a source cannot read.
        static func overview(sensors: SystemSensorsPanel?, gpu: SystemGPUPanel? = gpu()) -> SystemOverview {
            let calm = overview()
            return SystemOverview(
                now: now,
                range: .lastHour,
                cpu: calm.cpu,
                memory: calm.memory,
                network: calm.network,
                disk: calm.disk,
                battery: calm.battery,
                sensors: sensors,
                gpu: gpu,
                topUsers: calm.topUsers
            )
        }
    }
#endif
