// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Sample data for previews and tests of the metric dropdowns (A7a, A7b).
    ///
    /// The values now are the copy guide's sample vitals (§8): CPU 23% with a load of 2.41, memory 61% of 24 GB at
    /// normal pressure with no swap. The hour of history follows the shape of each frame's chart and ends at the value
    /// now. The apps are the copy guide's; the processes, their figures and the counts are made up. Illustrative only,
    /// never a measurement.
    enum DropdownSamples {
        static let now = GlanceSamples.now

        private static let gigabyte = 1_073_741_824.0

        /// A reading every five seconds over the hour before now, following a frame's polyline: x from 0 to 288
        /// across the hour, y from the top of the chart's 72; `value` maps a height to a reading.
        private static func series(_ shape: [(Double, Double)], value: (Double) -> Double) -> VitalSeries {
            let points = (0 ... 720).map { step in
                let across = Double(step) / 720 * 288
                let index = shape.lastIndex { $0.0 <= across } ?? 0
                let start = shape[index]
                let end = index + 1 < shape.count ? shape[index + 1] : start
                let share = end.0 > start.0 ? (across - start.0) / (end.0 - start.0) : 0
                let down = start.1 + (end.1 - start.1) * share
                return VitalPoint(time: now.addingTimeInterval(Double(step * 5 - 3600)), reading: .known(value(down)))
            }
            return VitalSeries(readInterval: 5, points: points)
        }

        /// A metric read once, a second ago, every second.
        private static func single(_ unit: VitalUnit, _ value: Double) -> VitalMetric {
            VitalMetric(unit: unit, availability: .available, series: VitalSeries(
                readInterval: 1,
                points: [VitalPoint(time: now.addingTimeInterval(-1), reading: .known(value))]
            ))
        }

        private static func available(_ unit: VitalUnit, _ series: VitalSeries) -> VitalMetric {
            VitalMetric(unit: unit, availability: .available, series: series)
        }

        private static func name(_ text: String) -> Observed<ObservedString> {
            .known(ObservedString(text))
        }

        private static func key(_ pid: Int32) -> ProcessKey {
            ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000 + Int64(pid))
        }

        private static func app(_ text: String) -> ProcessList.RowID {
            .app(ObservedString("/Applications/\(text).app"))
        }

        // MARK: CPU (A7a: user and system on a chart whose top is 60%)

        private static let userShape: [(Double, Double)] = [
            (0, 54), (24, 52), (48, 50), (58, 20), (70, 34), (96, 49), (120, 52), (144, 47), (168, 51), (192, 53),
            (216, 50), (240, 52), (264, 51), (288, 52),
        ]
        private static let systemShape: [(Double, Double)] = [
            (0, 66), (24, 65), (48, 64), (58, 58), (70, 62), (96, 65), (120, 66), (144, 64), (168, 65), (192, 66),
            (216, 65), (240, 65), (264, 64), (288, 65),
        ]

        private static func cpuShare(_ down: Double) -> Double {
            (72 - down) / 72 * 0.6
        }

        static let user = available(.fraction, series(userShape, value: cpuShare))
        static let system = available(.fraction, series(systemShape, value: cpuShare))
        static let usage = available(.fraction, VitalSeries(
            readInterval: 5,
            points: zip(user.series.points, system.series.points).map { user, system in
                guard case let .known(first) = user.reading,
                      case let .known(second) = system.reading else { return user }
                // Usage is read on its own, so it need not be the exact sum of the two shares.
                return VitalPoint(time: user.time, reading: .known(first + second + 0.005))
            }
        ))

        /// Twelve cores in an order of the kernel's: made up, not any Mac's.
        static let cores = [0.12, 0.10, 0.44, 0.38, 0.35, 0.31, 0.08, 0.06, 0.29, 0.27, 0.24, 0.20]
            .map { single(.fraction, $0) }

        static let loadAverages = [2.41, 2.18, 1.96].map { single(.load, $0) }

        static let cpuUsers = ProcessList(
            measure: .cpu,
            rows: [
                ProcessList.Row(id: app("Xcode"), name: name("Xcode"), figure: 0.05, members: [
                    ProcessList.Member(id: key(712), name: name("Xcode"), figure: .known(0.031)),
                    ProcessList.Member(id: key(744), name: name("SourceKitService"), figure: .known(0.011)),
                    ProcessList.Member(id: key(1903), name: name("swift-frontend"), figure: .known(0.005)),
                    ProcessList.Member(id: key(760), name: name("XCBBuildService"), figure: .known(0.002)),
                ], moreMembers: 3),
                ProcessList.Row(id: .process(key(2210)), name: name("node"), figure: 0.04, members: [], moreMembers: 0),
                ProcessList.Row(id: app("Safari"), name: name("Safari"), figure: 0.03, members: [
                    ProcessList.Member(id: key(640), name: name("Safari"), figure: .known(0.03)),
                ], moreMembers: 0),
                ProcessList.Row(id: app("Slack"), name: name("Slack"), figure: 0.01, members: [
                    ProcessList.Member(id: key(655), name: name("Slack"), figure: .known(0.01)),
                ], moreMembers: 2),
                ProcessList.Row(id: .process(key(2291)), name: name("git"), figure: 0.004, members: [], moreMembers: 0),
            ],
            scope: .yourProcesses,
            notReadable: 214,
            unranked: 0,
            notInList: .known(0.07)
        )

        /// A7a: the frame's values now, Xcode's row open as the frame has one actor open.
        static let cpu = CPUDropdown(
            usage: usage,
            user: user,
            system: system,
            cores: cores,
            loadAverages: loadAverages,
            coreCount: .known(12),
            bootTime: .known(now.addingTimeInterval(-(6 * 86400 + 4 * 3600))),
            topUsers: .known(cpuUsers),
            now: now
        )

        static let cpuOpen: Set<ProcessList.RowID> = [app("Xcode")]

        /// The states without a value: CPU in a gap, two cores with no reading, the load averages and the boot time
        /// not read yet, the top users' first pass, when no rate is known yet.
        static let cpuStates: CPUDropdown = {
            let gaps = [ObservationGap(from: now.addingTimeInterval(-20), to: now, reason: .sourceFailed)]
                .compactMap(\.self)
            let cut = { (metric: VitalMetric) in
                available(.fraction, VitalSeries(
                    readInterval: 5,
                    points: metric.series.points.filter { $0.time < now.addingTimeInterval(-600) },
                    gaps: gaps
                ))
            }
            let notRead = VitalMetric(unit: .load, availability: .notAnsweredYet, series: .empty)
            return CPUDropdown(
                usage: cut(usage),
                user: cut(user),
                system: cut(system),
                cores: cores.enumerated().map { index, core in
                    index == 3 || index == 9 ? VitalMetric(unit: .fraction, availability: .available, series: .empty)
                        : core
                },
                loadAverages: [notRead, notRead, notRead],
                coreCount: .known(12),
                bootTime: .unknown(.notReported),
                topUsers: .known(ProcessList(
                    measure: .cpu,
                    rows: [],
                    scope: .yourProcesses,
                    notReadable: 214,
                    unranked: 37,
                    notInList: .unknown(.notReported)
                )),
                now: now
            )
        }()

        // MARK: Memory (A7b: a chart whose top is 12 GB)

        private static let appShape: [(Double, Double)] = [
            (0, 20), (24, 19), (48, 18), (58, 14), (72, 15), (96, 15), (120, 14), (144, 14), (168, 13.5),
            (192, 13.5), (216, 13), (240, 13.5), (264, 13), (288, 13.2),
        ]
        private static let wiredShape: [(Double, Double)] = [
            (0, 54), (48, 54), (96, 53.6), (144, 53.6), (192, 53.4), (240, 53.4), (288, 53.4),
        ]
        private static let compressedShape: [(Double, Double)] = [
            (0, 64), (48, 63.5), (96, 63), (144, 62.5), (192, 62), (240, 62), (288, 61.8),
        ]

        private static func memoryBytes(_ down: Double) -> Double {
            ((72 - down) / 72 * 12 * gigabyte).rounded()
        }

        static let installed = Int64(24 * gigabyte)

        static let memory = MemoryDropdown(
            usedShare: single(.fraction, 14.6 / 24),
            used: single(.memoryBytes, 14.6 * gigabyte),
            app: available(.memoryBytes, series(appShape, value: memoryBytes)),
            wired: available(.memoryBytes, series(wiredShape, value: memoryBytes)),
            compressed: available(.memoryBytes, series(compressedShape, value: memoryBytes)),
            swapUsed: single(.memoryBytes, 0),
            swapTotal: single(.memoryBytes, 0),
            pressure: .normal,
            installed: .known(installed),
            topUsers: .known(ProcessList(
                measure: .memory,
                rows: [
                    ProcessList.Row(id: app("Xcode"), name: name("Xcode"), figure: 3.2 * gigabyte, members: [
                        ProcessList.Member(id: key(712), name: name("Xcode"), figure: .known(2.1 * gigabyte)),
                        ProcessList.Member(id: key(744), name: name("SourceKitService"), figure: .known(671_088_640)),
                        ProcessList.Member(id: key(1903), name: name("swift-frontend"), figure: .known(325_058_560)),
                        ProcessList.Member(id: key(1990), name: name("Simulator"), figure: .known(157_286_400)),
                    ], moreMembers: 0),
                    ProcessList.Row(id: app("Safari"), name: name("Safari"), figure: 1.1 * gigabyte, members: [
                        ProcessList.Member(id: key(640), name: name("Safari"), figure: .known(1.1 * gigabyte)),
                    ], moreMembers: 0),
                    ProcessList.Row(id: app("Slack"), name: name("Slack"), figure: 943_718_400, members: [
                        ProcessList.Member(id: key(655), name: name("Slack"), figure: .known(943_718_400)),
                    ], moreMembers: 0),
                    ProcessList.Row(id: app("Mail"), name: name("Mail"), figure: 440_401_920, members: [
                        ProcessList.Member(id: key(690), name: name("Mail"), figure: .known(440_401_920)),
                    ], moreMembers: 0),
                    ProcessList.Row(
                        id: .process(key(2210)),
                        name: name("node"),
                        figure: 398_458_880,
                        members: [],
                        moreMembers: 0
                    ),
                ],
                scope: .yourProcesses,
                notReadable: 214,
                unranked: 0,
                notInList: nil
            )),
            now: now
        )

        static let memoryOpen: Set<ProcessList.RowID> = [app("Xcode")]

        /// The states without a value: pressure not reported yet (it is reported only when it changes); compressed
        /// unavailable, so the bar of installed memory and its row are left out; swap set up and in use; the top users
        /// not read yet.
        static let memoryStates = MemoryDropdown(
            usedShare: memory.usedShare,
            used: memory.used,
            app: memory.app,
            wired: memory.wired,
            compressed: VitalMetric(unit: .memoryBytes, availability: .unavailable(nil), series: .empty),
            swapUsed: single(.memoryBytes, 1.5 * gigabyte),
            swapTotal: single(.memoryBytes, 4 * gigabyte),
            pressure: .notReadYet,
            installed: .known(installed),
            topUsers: .unknown(.notReported),
            now: now
        )
    }
#endif
