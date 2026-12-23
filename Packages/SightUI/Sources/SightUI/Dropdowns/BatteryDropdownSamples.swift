// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Sample data for previews and tests of the battery dropdown (A7e).
    ///
    /// The values now are the copy guide's sample vitals (§8): the battery at 78%, on battery, 5 h 12 min left. The
    /// last hour falls from 94% to 78% in whole percents, as the demo's does (`SampleVitals+Power`), and ends at the
    /// value now. A maximum capacity of 91% and a condition of "Good" are the frame's "Health 91%": the demo's battery
    /// has the capacity and publishes no condition, so the condition is in this sample only to show its row. The apps
    /// are the copy guide's; the watts and the counts are made up. Illustrative only, never a measurement.
    enum BatteryDropdownSamples {
        static let now = DropdownSamples.now

        /// A reading every five seconds over the hour before now, through the breakpoints given as minutes into the
        /// hour and a charge in percent, in whole percents as Apple's batteries report it.
        private static func hour(_ shape: [(minute: Double, percent: Double)]) -> VitalMetric {
            let points = (0 ... 720).map { step -> VitalPoint in
                let minute = Double(step) / 12
                let index = shape.lastIndex { $0.minute <= minute } ?? 0
                let start = shape[index]
                let end = index + 1 < shape.count ? shape[index + 1] : start
                let share = end.minute > start.minute ? (minute - start.minute) / (end.minute - start.minute) : 0
                let percent = (start.percent + (end.percent - start.percent) * share).rounded()
                return VitalPoint(time: now.addingTimeInterval(Double(step * 5 - 3600)), reading: .known(percent / 100))
            }
            return VitalMetric(unit: .fraction, availability: .available, series: VitalSeries(
                readInterval: 5,
                points: points
            ))
        }

        /// A share read once, a second ago, and every second.
        private static func single(_ value: Double) -> VitalMetric {
            VitalMetric(unit: .fraction, availability: .available, series: VitalSeries(
                readInterval: 1,
                points: [VitalPoint(time: now.addingTimeInterval(-1), reading: .known(value))]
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

        /// 94% an hour ago, a faster fall while a build ran, and 78% now.
        static let charge = hour([(0, 94), (12, 92), (16, 88), (38, 84), (60, 78)])

        /// 36% an hour ago, charging to 41% now.
        static let chargingCharge = hour([(0, 36), (60, 41)])

        /// The time to empty at now: 5 h 12 min (copy guide §8).
        static let timeToEmpty: TimeInterval = 5 * 3600 + 12 * 60

        /// A time to full, while charging: 42 min.
        static let timeToFull: TimeInterval = 42 * 60

        /// The frame's 91%, here read from a battery that publishes it.
        static let maximumCapacity = single(0.91)

        /// The apps that draw the most power, in watts. Xcode has more processes than a row shows.
        static let powerUsers = ProcessList(
            measure: .power,
            rows: [
                ProcessList.Row(id: app("Xcode"), name: name("Xcode"), figure: 3.4, members: [
                    ProcessList.Member(id: key(712), name: name("Xcode"), figure: .known(2.1)),
                    ProcessList.Member(id: key(744), name: name("SourceKitService"), figure: .known(0.8)),
                    ProcessList.Member(id: key(1903), name: name("swift-frontend"), figure: .known(0.4)),
                ], moreMembers: 2),
                ProcessList.Row(id: app("Safari"), name: name("Safari"), figure: 1.1, members: [
                    ProcessList.Member(id: key(640), name: name("Safari"), figure: .known(1.1)),
                ], moreMembers: 0),
                ProcessList.Row(id: app("Slack"), name: name("Slack"), figure: 0.6, members: [
                    ProcessList.Member(id: key(655), name: name("Slack"), figure: .known(0.6)),
                ], moreMembers: 1),
                ProcessList.Row(id: app("Mail"), name: name("Mail"), figure: 0.2, members: [
                    ProcessList.Member(id: key(690), name: name("Mail"), figure: .known(0.2)),
                ], moreMembers: 0),
                ProcessList.Row(id: .process(key(2210)), name: name("node"), figure: 0.04, members: [], moreMembers: 0),
            ],
            scope: .yourProcesses,
            notReadable: 214,
            unranked: 0,
            notInList: nil
        )

        /// A7e as the frame draws it: 78%, on battery, 5 h 12 min left, the maximum capacity and condition rows, and
        /// the top users by power.
        static let battery = BatteryDropdown(
            charge: charge,
            state: .onBattery,
            timeToEmpty: .known(timeToEmpty),
            timeToFull: .unknown(.notReported),
            maximumCapacity: maximumCapacity,
            condition: .good,
            topUsers: .known(powerUsers),
            now: now
        )

        /// The rows open at first: Xcode's, as the other dropdowns have one open.
        static let open: Set<ProcessList.RowID> = [app("Xcode")]

        /// The states without a value, in one dropdown: charging with the time to full still being estimated, a
        /// maximum capacity the battery publishes and has not been read yet, a condition that says to check the
        /// battery, and the top users before the first pass.
        static let states = BatteryDropdown(
            charge: chargingCharge,
            state: .charging,
            timeToEmpty: .unknown(.notReported),
            timeToFull: .unknown(.notReported),
            maximumCapacity: VitalMetric(unit: .fraction, availability: .available, series: .empty),
            condition: .checkBattery,
            topUsers: .unknown(.notReported),
            now: now
        )
    }
#endif
