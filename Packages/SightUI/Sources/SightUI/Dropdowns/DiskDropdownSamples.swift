// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Sample data for previews and tests of the disk dropdown (A7d).
    ///
    /// The values now are the copy guide's sample vitals (§8): the startup volume "Macintosh HD" with 412 GB free of
    /// 994 GB, "Backup", external, with 1.2 TB free of 2.0 TB, reads of 18 MB/s and writes of 6.0 MB/s. The hour of
    /// history follows the shape of the frame's chart and ends at the value now. The apps are the frame's; the
    /// processes, their figures, the volumes' instances and the counts are made up. Illustrative only, never a
    /// measurement, and nothing here was read from a Mac.
    enum DiskDropdownSamples {
        static let now = DropdownSamples.now

        /// A reading every five seconds over the hour before now, following a frame's polyline: x from 0 to 288 across
        /// the hour, y from the top of the chart's 72; `value` maps a height to a rate.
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

        // MARK: The rates (A7d: reads peak near 52 MB/s at 09:14, writes stay under 25)

        private static let readShape: [(Double, Double)] = [
            (0, 62), (24, 60), (48, 54), (60, 14), (72, 20), (90, 56), (120, 58), (150, 50), (168, 60), (192, 57),
            (216, 52), (240, 55), (264, 50), (288, 52),
        ]
        private static let writeShape: [(Double, Double)] = [
            (0, 68), (48, 66), (60, 44), (76, 48), (96, 66), (150, 65), (192, 66), (216, 62), (240, 66), (288, 65),
        ]

        /// The frame's reads end at 18 MB/s, 20 of the chart's 72 above its floor.
        static let read = VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: series(readShape) { (72 - $0) / 20 * 18_000_000 }
        )

        /// The frame's writes end at 6.0 MB/s, 7 of the chart's 72 above its floor.
        static let write = VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: series(writeShape) { (72 - $0) / 7 * 6_000_000 }
        )

        // MARK: Volumes

        /// A size read once, a second ago, every ten seconds as the space source is.
        private static func space(_ bytes: Double) -> VitalMetric {
            VitalMetric(unit: .bytes, availability: .available, series: VitalSeries(
                readInterval: 10,
                points: [VitalPoint(time: now.addingTimeInterval(-1), reading: .known(bytes))]
            ))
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

        /// The startup volume of the copy guide's sample Mac: 412 GB free of 994 GB, 59% used.
        static let macintoshHD = DiskDropdown.Volume(
            instance: ObservedString("5D2E8B1A-3C4F-4A67-9B01-7E6F2A9C1D30"),
            name: name("Macintosh HD"),
            isStartup: .known(true),
            isInternal: .known(true),
            available: space(412_000_000_000),
            total: .known(994_000_000_000)
        )

        /// The copy guide's external volume: 1.2 TB free of 2.0 TB, 40% used.
        static let backup = DiskDropdown.Volume(
            instance: ObservedString("A91C47E2-6B0D-4E58-8F23-1D5C7B3E9A64"),
            name: name("Backup"),
            isStartup: .known(false),
            isInternal: .known(false),
            available: space(1_200_000_000_000),
            total: .known(2_000_000_000_000)
        )

        // MARK: Top users (A7d: Xcode open; by app until agents, M2)

        static let diskUsers = ProcessList(
            measure: .disk,
            rows: [
                ProcessList.Row(id: app("Xcode"), name: name("Xcode"), figure: 9_400_000, members: [
                    ProcessList.Member(id: key(712), name: name("Xcode"), figure: .known(5_100_000)),
                    ProcessList.Member(id: key(1903), name: name("swift-frontend"), figure: .known(3_200_000)),
                    ProcessList.Member(id: key(744), name: name("SourceKitService"), figure: .known(1_100_000)),
                ], moreMembers: 0),
                ProcessList.Row(
                    id: .process(key(2210)),
                    name: name("node"),
                    figure: 6_200_000,
                    members: [],
                    moreMembers: 0
                ),
                ProcessList.Row(
                    id: .process(key(310)),
                    name: name("mds_stores"),
                    figure: 4_800_000,
                    members: [],
                    moreMembers: 0
                ),
                ProcessList.Row(id: app("Cursor"), name: name("Cursor"), figure: 2_100_000, members: [
                    ProcessList.Member(id: key(655), name: name("Cursor"), figure: .known(2_100_000)),
                ], moreMembers: 3),
            ],
            scope: .yourProcesses,
            notReadable: 214,
            unranked: 0,
            notInList: nil
        )

        /// A7d: the frame's values now, Xcode's row open as the frame has one actor open.
        static let disk = DiskDropdown(
            read: read,
            write: write,
            volumes: .known([backup, macintoshHD]),
            topUsers: .known(diskUsers),
            now: now
        )

        static let diskOpen: Set<ProcessList.RowID> = [app("Xcode")]

        // MARK: States without a value

        /// A metric whose last readings are before a gap that runs to now.
        private static func inGap(_ metric: VitalMetric, from start: TimeInterval = -20) -> VitalMetric {
            let gaps = [ObservationGap(from: now.addingTimeInterval(start), to: now, reason: .sourceFailed)]
                .compactMap(\.self)
            return VitalMetric(unit: metric.unit, availability: .available, series: VitalSeries(
                readInterval: metric.series.readInterval,
                points: metric.series.points.filter { $0.time < now.addingTimeInterval(-600) },
                gaps: gaps
            ))
        }

        private static func volume(
            _ id: String,
            _ text: String?,
            isInternal: Observed<Bool>,
            available: VitalMetric,
            total: Observed<Int64>
        ) -> DiskDropdown.Volume {
            DiskDropdown.Volume(
                instance: ObservedString(id),
                name: text.map(name) ?? .unknown(.notReported),
                isStartup: .known(false),
                isInternal: isInternal,
                available: available,
                total: total
            )
        }

        /// The states without a value: reads in a gap and writes not read yet; the startup volume's free space in a
        /// gap, so the header says "No reading" beside its size; a volume not read yet, one with no readable name
        /// that is unavailable, one whose free space is above its size, and one whose size is not reported, so its free
        /// space stands alone; and the top users' first pass.
        static let diskStates = DiskDropdown(
            read: inGap(read),
            write: VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty),
            volumes: .known([
                DiskDropdown.Volume(
                    instance: macintoshHD.instance,
                    name: macintoshHD.name,
                    isStartup: macintoshHD.isStartup,
                    isInternal: macintoshHD.isInternal,
                    available: inGap(macintoshHD.available, from: -5),
                    total: macintoshHD.total
                ),
                volume(
                    "C3B8D0F4-27A1-4B9E-A5C6-0E81F7D2B493",
                    "Backup",
                    isInternal: .known(false),
                    available: VitalMetric(unit: .bytes, availability: .notAnsweredYet, series: .empty),
                    total: .known(2_000_000_000_000)
                ),
                volume(
                    "0F6A5E19-8D3C-4C72-B1E4-92A7D5C80B36",
                    nil,
                    isInternal: .known(false),
                    available: VitalMetric(unit: .bytes, availability: .unavailable(nil), series: .empty),
                    total: .unknown(.notCovered)
                ),
                volume(
                    "7E4B2C98-1F05-4D63-8A7B-C5D9E3F61A20",
                    "Archive",
                    isInternal: .known(false),
                    available: space(600_000_000_000),
                    total: .known(500_000_000_000)
                ),
                volume(
                    "E2D71A06-95B3-4F48-A0C1-6B8E4D27F953",
                    "Scratch",
                    isInternal: .unknown(.notReported),
                    available: space(80_000_000_000),
                    total: .unknown(.notReported)
                ),
            ]),
            topUsers: .unknown(.notReported),
            now: now
        )
    }
#endif
