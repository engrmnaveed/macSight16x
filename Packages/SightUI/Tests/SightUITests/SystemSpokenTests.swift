// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for the System overview, pinned word for word against the plan's §8, copy guide §5 and §7:
/// a chart's name, range, values, highest point and breaks, a header, a row of a panel, a row of the table and a
/// process. Whether each view attaches its words is for the accessibility pass (M1-17).
struct SystemSpokenTests {
    private let formatter = FixedRendering.formatter
    private let now = SystemSamples.now
    /// The narrow no-break space the system puts before "AM".
    private let nnbsp = "\u{202F}"

    // MARK: Words read

    /// A chart over the hour with its highest point at 9:14 AM, as the copy guide's example reads (A7).
    private func line(
        value: Double,
        peak: Double,
        unit: VitalUnit = .fraction,
        note: ChartNote = .none
    ) -> SystemMetricLine {
        let points = [
            VitalPoint(time: now.addingTimeInterval(-3600), reading: .known(peak / 4)),
            VitalPoint(time: now.addingTimeInterval(-48 * 60), reading: .known(peak)),
            VitalPoint(time: now.addingTimeInterval(-600), reading: .known(peak / 2)),
            VitalPoint(time: now.addingTimeInterval(-1), reading: .known(value)),
        ]
        return SystemMetricLine(
            now: SystemSamples.recent(unit, value),
            history: VitalSeries(readInterval: 1, points: points),
            note: note
        )
    }

    @Test func `a chart of one line reads its name and range, then its value and its highest point`() {
        let spoken = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", line(value: 0.17, peak: 0.44))],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(spoken == SpokenElement(label: "CPU, last hour", value: "17%, highest 44% at 9:14\(nnbsp)AM."))
    }

    @Test func `a chart of two lines names each`() {
        let spoken = SystemSpoken.chart(
            "Network",
            lines: [
                ("Received", line(value: 4_200_000, peak: 5_000_000, unit: .bytesPerSecond)),
                ("Sent", line(value: 310_000, peak: 400_000, unit: .bytesPerSecond)),
            ],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(spoken.label == "Network, last hour")
        #expect(
            spoken.value == "Received, 4.2 megabytes per second, highest 5.0 megabytes per second at 9:14\(nnbsp)AM. "
                + "Sent, 310 kilobytes per second, highest 400 kilobytes per second at 9:14\(nnbsp)AM."
        )
    }

    @Test(arguments: [
        (ChartRange.last24Hours, "CPU, last 24 hours"), (.last7Days, "CPU, last 7 days"),
        (.last30Days, "CPU, last 30 days"),
    ])
    func `the range is read after the name`(range: ChartRange, label: String) {
        let spoken = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", line(value: 0.17, peak: 0.44))],
            range: range,
            now: now,
            formatter: formatter
        )
        #expect(spoken.label == label)
    }

    /// The highest point of a longer range names its day when that is not today.
    @Test func `a highest point on another day says which`() {
        let points = [
            VitalPoint(time: now.addingTimeInterval(-86400 - 3600), reading: .known(0.44)),
            VitalPoint(time: now.addingTimeInterval(-1), reading: .known(0.17)),
        ]
        let line = SystemMetricLine(
            now: SystemSamples.recent(.fraction, 0.17),
            history: VitalSeries(readInterval: 1, points: points)
        )
        let spoken = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", line)],
            range: .last7Days,
            now: now,
            formatter: formatter
        )
        #expect(spoken.value == "17%, highest 44%, yesterday at 9:02\(nnbsp)AM.")
        let older = [
            VitalPoint(time: now.addingTimeInterval(-3 * 86400 - 3600), reading: .known(0.44)),
            VitalPoint(time: now.addingTimeInterval(-1), reading: .known(0.17)),
        ]
        let olderLine = SystemMetricLine(
            now: SystemSamples.recent(.fraction, 0.17),
            history: VitalSeries(readInterval: 1, points: older)
        )
        let again = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", olderLine)],
            range: .last7Days,
            now: now,
            formatter: formatter
        )
        #expect(again.value == "17%, highest 44%, Nov 29 at 9:02\(nnbsp)AM.")
    }

    /// The breaks are read after the values, each with its times, once for the chart.
    @Test func `the breaks are read after the values`() {
        let note = ChartNote(
            breaks: [DateInterval(start: now.addingTimeInterval(-3000), end: now.addingTimeInterval(-1800))]
        )
        let spoken = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", line(value: 0.17, peak: 0.44, note: note))],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(spoken
            .value == "17%, highest 44% at 9:14\(nnbsp)AM. No readings from 9:12\(nnbsp)AM to 9:32\(nnbsp)AM.")
    }

    /// The same sentence from two lines is read once.
    @Test func `a break two lines share is read once`() {
        let note = ChartNote(
            breaks: [DateInterval(start: now.addingTimeInterval(-3000), end: now.addingTimeInterval(-1800))]
        )
        let spoken = SystemSpoken.chart(
            "Disk",
            lines: [
                ("Read", line(value: 1e6, peak: 2e6, unit: .bytesPerSecond, note: note)),
                ("Write", line(value: 1e5, peak: 2e5, unit: .bytesPerSecond, note: note)),
            ],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(spoken.value.components(separatedBy: "No readings from").count == 2)
    }

    /// A line that is not read yet or cannot be read says so in its value and has no highest point: nothing is read as
    /// zero.
    @Test func `a chart whose source cannot be read says so and names no peak`() {
        let missing = SystemMetricLine(VitalMetric(
            unit: .fraction,
            availability: .unavailable(.notOnThisMac),
            series: .empty
        ))
        let spoken = SystemSpoken.chart(
            "Battery",
            lines: [("Battery", missing)],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(spoken == SpokenElement(label: "Battery, last hour", value: "not available on this Mac."))
        let notRead = SystemSpoken.chart(
            "CPU",
            lines: [("CPU", .notAnswered(.fraction))],
            range: .lastHour,
            now: now,
            formatter: formatter
        )
        #expect(notRead.value == "not read yet.")
    }

    @Test func `a header reads as one heading, its name and then its value and second line`() {
        #expect(SystemSpoken.header("CPU", parts: ["23%", "load 2.41"]) == SpokenElement(
            label: "CPU",
            value: "23%, load 2.41"
        ))
    }

    @Test func `a row of a panel reads its name and its figure`() {
        let figure = SystemFigure.cpu.readout(.known(0.05), formatter: formatter)
        #expect(SystemSpoken.row(name: "Xcode", figure: figure) == SpokenElement(label: "Xcode", value: "5%"))
        let none = SystemFigure.cpu.readout(.unknown(.notReported), formatter: formatter)
        #expect(SystemSpoken.row(name: "Xcode", figure: none).value == "no reading right now")
        let bad = SystemFigure.cpu.readout(.known(-1), formatter: formatter)
        #expect(SystemSpoken.row(name: "Xcode", figure: bad).value == "no valid reading")
    }

    @Test func `a row of the table reads its name, its processes and each figure with its label`() {
        let model = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        guard case let .rows(rows) = model.body else {
            Issue.record("the sample table has rows")
            return
        }
        #expect(rows[0].spoken == SpokenElement(
            label: "Claude Code",
            value: "4 processes, CPU 9%, memory 1.4 gigabytes, power 2.4 watts"
        ))
        #expect(rows[1].spoken.value == "6 processes, CPU 5%, memory 3.2 gigabytes, power 1.4 watts")
        let lone = SystemTableRow(
            id: SystemSamples.app("Lone"),
            name: .known(ObservedString("Lone")),
            processCount: 1,
            cpu: .unknown(.notReported),
            memory: .known(-1),
            power: .unknown(.notCovered),
            members: [],
            moreMembers: 0
        )
        let table = SystemTableModel(
            .known(SystemTopUsers(rows: [lone], moreApps: 0, scope: .yourProcesses, notReadable: 0)),
            formatter: formatter
        )
        guard case let .rows(loneRows) = table.body else { return }
        #expect(loneRows[0].spoken.value
            == "1 process, CPU no reading right now, memory no valid reading, power not available")
    }

    @Test func `the opened macOS row says how many more and speaks pids at inspection depth`() throws {
        #expect(SystemSamples.table.rows[3].id == .macOS)
        let members = (101 ... 104).map {
            SystemSamples.process(Int32($0), "worker", cpu: 0.002, memory: 1000, power: 0.01)
        }
        let group = SystemSamples.row(
            "macOS", id: .macOS, processes: 212, cpu: 0.03, memory: 2.1 * SystemSamples.gigabyte,
            power: 0.7, members: members, more: 208
        )
        let table = SystemTopUsers(rows: [group], moreApps: 0, scope: .yourProcesses, notReadable: 214)
        let model = SystemTableModel(.known(table), formatter: formatter)
        guard case let .rows(rows) = model.body else {
            Issue.record("Missing table")
            return
        }
        let row = try #require(rows.first)
        #expect(row.canOpen && row.isApp)
        #expect(row.spoken.label == "macOS")
        #expect(row.spoken.value == "212 processes, CPU 3%, memory 2.1 gigabytes, power 0.7 watts")
        #expect(row.members.count == 4)
        #expect(row.more == "208 more")
        #expect(row.members[0].spoken(showsPID: true).value.hasPrefix("PID 101, "))
        #expect(!row.members[0].spoken(showsPID: false).value.contains("PID"))
        #expect(DropdownSpoken.openButton(name: row.name, isOpen: false).label == "Show the processes behind macOS")
        #expect(DropdownSpoken.openButton(name: row.name, isOpen: true).label == "Hide the processes behind macOS")
    }

    /// The pid is read from 16×, with the name and each figure; at 4× it is not.
    @Test func `a process reads its pid only from 16 times`() throws {
        let model = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        guard case let .rows(rows) = model.body else { return }
        let node = try #require(rows[0].members.first)
        #expect(node.spoken(showsPID: true) == SpokenElement(
            label: "node",
            value: "PID 47102, CPU 6%, memory 782 megabytes, power 1.6 watts"
        ))
        #expect(node.spoken(showsPID: false) == SpokenElement(
            label: "node",
            value: "CPU 6%, memory 782 megabytes, power 1.6 watts"
        ))
    }

    @Test func `the chevron and the CPU panel say what they do`() {
        #expect(DropdownSpoken.openButton(name: "Xcode", isOpen: false)
            == SpokenElement(label: "Show the processes behind Xcode"))
        #expect(DropdownSpoken.openButton(name: "Xcode", isOpen: true)
            == SpokenElement(label: "Hide the processes behind Xcode"))
        #expect(SystemText.showsCPUDetail == "Shows CPU detail")
    }

    /// Observed names are shown through the display functions: control characters and invisible marks are taken out,
    /// and a name with nothing readable left says so.
    @Test func `a name read from the system is shown through the display functions`() {
        let user = SystemPanelUser(
            id: .app(ObservedString("/Applications/X.app")),
            name: .known(ObservedString("Xc\u{202E}ode\u{0007}\n")),
            figure: .known(0.1)
        )
        #expect(ProcessList.shownName(user.name) == "Xcode ")
        let empty = SystemPanelUser(id: user.id, name: .known(ObservedString("\u{200B}")), figure: .known(0.1))
        #expect(ProcessList.shownName(empty.name) == "No readable name")
        #expect(ProcessList.shownName(.unknown(.notReported)) == "No readable name")
    }
}
