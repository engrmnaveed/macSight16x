// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Sample data for previews and tests of Glance's vitals regions.
    ///
    /// The values now are the copy guide's sample vitals (§8): CPU 23%, memory 61%, network ↓ 4.2 MB/s ↑ 310 KB/s,
    /// battery 78%, disk 412 GB free. The copy guide gives no history, so each minute of readings follows the shape of
    /// the frame's sparkline (A3) and ends at the value now. Illustrative only, never a measurement.
    enum GlanceSamples {
        /// The sample day's "now" (copy guide §8). Only differences between times matter to the strip.
        static let now = Date(timeIntervalSince1970: 1_796_205_720)

        // MARK: Shapes of the frame's sparklines: (x from 0 to 64, y from the top)

        private static let cpuShape: [(Double, Double)] = [
            (0, 11), (6, 10), (12, 12), (18, 9), (24, 10), (30, 7), (36, 9), (42, 8), (48, 10), (54, 6), (60, 8), (
                64,
                9
            ),
        ]
        private static let memoryShape: [(Double, Double)] = [
            (0, 7), (10, 7), (20, 6.5), (30, 6.5), (40, 6), (50, 6), (64, 6),
        ]
        private static let receivedShape: [(Double, Double)] = [
            (0, 9), (8, 8), (16, 4), (24, 6), (32, 3), (40, 5), (48, 2), (56, 4), (64, 3),
        ]
        private static let sentShape: [(Double, Double)] = [
            (0, 11), (8, 10.5), (16, 10), (24, 10.5), (32, 9.5), (40, 10), (48, 10.5), (56, 10), (64, 10),
        ]
        private static let batteryShape: [(Double, Double)] = [(0, 3), (16, 4), (32, 5), (48, 6), (64, 7)]

        /// One reading a second over the minute before now, following a shape: `value` maps a shape's height to a
        /// reading.
        private static func series(_ shape: [(Double, Double)], value: (Double) -> Double) -> VitalSeries {
            let points = (0 ... 60).map { second in
                let across = Double(second) / 60 * 64
                let index = shape.lastIndex { $0.0 <= across } ?? 0
                let start = shape[index]
                let end = index + 1 < shape.count ? shape[index + 1] : start
                let share = end.0 > start.0 ? (across - start.0) / (end.0 - start.0) : 0
                let down = start.1 + (end.1 - start.1) * share
                return VitalPoint(time: now.addingTimeInterval(Double(second - 60)), reading: .known(value(down)))
            }
            return VitalSeries(readInterval: 1, points: points)
        }

        // MARK: Metrics

        static let cpu = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: series(cpuShape) { 0.23 + (9 - $0) / 32 }
        )
        static let memory = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: series(memoryShape) { 0.61 + (6 - $0) / 16 }
        )
        static let received = VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: series(receivedShape) { 4_200_000 * (12 - $0) / 9 }
        )
        static let sent = VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: series(sentShape) { 310_000 * (12 - $0) / 2 }
        )
        static let battery = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: series(batteryShape) { 0.78 + (7 - $0) / 160 }
        )
        static let diskFree = VitalMetric(
            unit: .bytes,
            availability: .available,
            series: VitalSeries(
                readInterval: 30,
                points: [VitalPoint(time: now.addingTimeInterval(-30), reading: .known(412_000_000_000))]
            )
        )

        /// Free space as a share of the disk, 412 GB of 994 GB, read every 30 seconds: the line is held to now.
        static let diskFreeShare = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: 30, points: [-90.0, -60, -30].map {
                VitalPoint(time: now.addingTimeInterval($0), reading: .known(412.0 / 994))
            })
        )

        // MARK: Tiles and models

        static let tiles: [GlanceVitalsTile] = [
            GlanceVitalsTile(kind: .cpu, content: .single(cpu)),
            GlanceVitalsTile(kind: .memory, content: .single(memory)),
            GlanceVitalsTile(kind: .network, content: .receivedAndSent(received: received, sent: sent)),
            GlanceVitalsTile(kind: .battery, content: .single(battery)),
        ]

        /// The same tiles half a minute after the Mac went offline: nothing moves (F1: "↓ 0 KB/s", "↑ 0 KB/s").
        static let offlineTiles: [GlanceVitalsTile] = {
            let stopped = { (metric: VitalMetric) in
                let points = metric.series.points.map { point in
                    point.time < now.addingTimeInterval(-30) ? point : VitalPoint(time: point.time, reading: .known(0))
                }
                return VitalMetric(
                    unit: metric.unit,
                    availability: .available,
                    series: VitalSeries(readInterval: metric.series.readInterval, points: points)
                )
            }
            let network = GlanceVitalsTile(
                kind: .network, content: .receivedAndSent(received: stopped(received), sent: stopped(sent))
            )
            return tiles.map { $0.kind == .network ? network : $0 }
        }()

        /// The calm meter of every mock-up (A1): CPU one cell, memory two, network two, agents three.
        static let calmMeter = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)

        /// The same with nothing moving on the network.
        static let offlineMeter = MeterPicture(cpu: 1, memory: 2, network: 0, agents: 3)

        /// The first-run meter (A5): the agents row is empty, since agents are not visible yet.
        static let firstRunMeter = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)

        // MARK: The copy guide's sentences (§4), as `SightExplain` will compose them

        /// A5: before network visibility is on.
        static let firstRunStatus = GlanceStatus(sentence: "Vitals are live.", detail: nil)

        /// A5: first run.
        static let firstRun = GlanceVitalsModel(
            status: firstRunStatus,
            meter: firstRunMeter,
            tiles: tiles,
            now: now
        )

        /// A3: calm, two agents working.
        static let calm = GlanceVitalsModel(
            status: GlanceStatus(sentence: "All quiet.", detail: "2 agents working."),
            meter: calmMeter,
            tiles: tiles,
            now: now
        )

        /// The strip's states, offline: CPU not read yet, memory inside a gap, network with a gap in the middle of its
        /// minute and nothing moving since (F1, offline: "↓ 0 KB/s", "↑ 0 KB/s"), battery unavailable.
        static let states: GlanceVitalsModel = {
            let window = DateInterval(start: now.addingTimeInterval(-60), end: now)
            let memoryPoints = memory.series.points.filter { $0.time < now.addingTimeInterval(-12) }
            let gapInMemory = [ObservationGap(from: now.addingTimeInterval(-11), to: now, reason: .sourceFailed)]
                .compactMap(\.self)
            let midStart = window.start.addingTimeInterval(25)
            let midEnd = window.start.addingTimeInterval(35)
            let midGap = [ObservationGap(from: midStart, to: midEnd, reason: .notRunning)].compactMap(\.self)
            // Live rates until the gap, nothing moving after it.
            let cut = { (series: VitalSeries) in
                VitalSeries(
                    readInterval: series.readInterval,
                    points: series.points.compactMap { point in
                        if point.time < midStart {
                            return point
                        }
                        if point.time < midEnd {
                            return nil
                        }
                        return VitalPoint(time: point.time, reading: .known(0))
                    },
                    gaps: midGap
                )
            }
            return GlanceVitalsModel(
                status: GlanceStatus(sentence: "Vitals are live.", detail: "This Mac is offline."),
                meter: firstRunMeter,
                tiles: [
                    GlanceVitalsTile(kind: .cpu, content: .single(
                        VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty)
                    )),
                    GlanceVitalsTile(kind: .memory, content: .single(
                        VitalMetric(
                            unit: .fraction,
                            availability: .available,
                            series: VitalSeries(readInterval: 1, points: memoryPoints, gaps: gapInMemory)
                        )
                    )),
                    GlanceVitalsTile(kind: .network, content: .receivedAndSent(
                        received: VitalMetric(
                            unit: .bytesPerSecond,
                            availability: .available,
                            series: cut(received.series)
                        ),
                        sent: VitalMetric(unit: .bytesPerSecond, availability: .available, series: cut(sent.series))
                    )),
                    GlanceVitalsTile(kind: .battery, content: .single(
                        VitalMetric(unit: .fraction, availability: .unavailable(nil), series: .empty)
                    )),
                ],
                now: now
            )
        }()

        /// A Mac without a battery: disk in its place.
        static let desktop = GlanceVitalsModel(
            status: firstRunStatus,
            meter: firstRunMeter,
            tiles: Array(tiles.prefix(3)) + [
                GlanceVitalsTile(kind: .disk, content: .valueWithLine(value: diskFree, line: diskFreeShare)),
            ],
            now: now
        )

        /// A US English formatter in a fixed time zone, so previews and tests read the same everywhere.
        static let formatter = FixedRendering.formatter
    }
#endif
