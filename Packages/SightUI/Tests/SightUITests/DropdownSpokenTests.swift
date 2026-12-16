// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for each part of the dropdowns that is put together from more than one piece (copy guide
/// §5), pinned word for word. Whether a view attaches each one is checked in the accessibility pass (M1-17).
@MainActor
struct DropdownSpokenTests {
    private let formatter = VitalsFixture.formatter
    private nonisolated static let gigabyte = 1_073_741_824.0

    private func readout(_ metric: VitalMetric, in window: DateInterval) -> VitalReadout {
        VitalReadout(metric: metric, window: window, scale: .fraction, formatter: formatter)
    }

    // MARK: Header

    /// The name, then the value and the second line: one heading.
    @Test func `the header reads its name, its value and its second line`() {
        let cpu = DropdownSamples.cpu
        #expect(DropdownSpoken.header(
            VitalsText.cpu,
            readout: readout(cpu.usage, in: cpu.window),
            detail: cpu.detail(formatter)
        ) == SpokenElement(label: "CPU", value: "23%, 12 cores"))
        let memory = DropdownSamples.memory
        #expect(DropdownSpoken.header(
            VitalsText.memory,
            readout: readout(memory.usedShare, in: memory.window),
            detail: memory.detail(formatter)
        ) == SpokenElement(label: "Memory", value: "61%, 15 gigabytes used of 24 gigabytes"))
        #expect(DropdownSpoken.header(
            VitalsText.cpu,
            readout: readout(cpu.usage, in: cpu.window),
            detail: nil
        ) == SpokenElement(label: "CPU", value: "23%"))
    }

    @Test func `the back button reads Back`() {
        #expect(DropdownSpoken.back == SpokenElement(label: "Back"))
    }

    // MARK: CPU

    @Test func `the core bars read their count and range, and how many have no reading`() {
        let spoken = { (values: [Double?]) in DropdownSpoken.cores(values, formatter: formatter) }
        #expect(spoken([0.06, 0.44, 0.2]) == SpokenElement(label: "Cores", value: "3 cores, from 6% to 44%"))
        #expect(spoken([0.5, nil]).value == "2 cores, from 50% to 50%, 1 with no reading")
        #expect(spoken([nil]).value == "1 core, 1 with no reading")
        let cpu = DropdownSamples.cpu
        #expect(spoken(cpu.cores.map { $0.currentValue(at: cpu.now) }).value == "12 cores, from 6% to 44%")
    }

    /// The split bar names both parts with their figures.
    @Test func `the user and system bar reads both labels with their figures`() {
        let cpu = DropdownSamples.cpu
        #expect(DropdownSpoken.userAndSystem(
            user: readout(cpu.user, in: cpu.window),
            system: readout(cpu.system, in: cpu.window)
        ) == SpokenElement(label: "User and system", value: "User, 17%, System, 6%"))
    }

    /// Each load average with its span; three of the same state without a value, once.
    @Test func `the load averages read each value with its span`() {
        let cpu = DropdownSamples.cpu
        #expect(DropdownSpoken.loadAverages(cpu.loadAverages.map { readout($0, in: cpu.window) }) == SpokenElement(
            label: "Load average",
            value: "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes"
        ))
        let states = DropdownSamples.cpuStates
        #expect(DropdownSpoken.loadAverages(states.loadAverages.map { readout($0, in: states.window) })
            == SpokenElement(label: "Load average", value: "not read yet"))
    }

    @Test func `the chart reads each series now and its highest point`() {
        let series = [
            ChartSeries(label: "User", metric: DropdownSamples.user, line: .solid),
            ChartSeries(label: "System", metric: DropdownSamples.system, line: .dashed),
        ]
        let spoken = VitalChart.spoken(series, window: DropdownSamples.cpu.window, formatter: formatter)
        // US English puts a narrow no-break space before "AM".
        #expect(spoken == "User, 17%, highest 43% at 9:14\u{202F}AM. System, 6%, highest 12% at 9:14\u{202F}AM.")
        let none = [ChartSeries(label: "User", metric: VitalsFixture.metric(.fraction, .empty), line: .solid)]
        #expect(VitalChart.spoken(none, window: VitalsFixture.window, formatter: formatter) == "User, not read yet.")
        #expect(DropdownText.chart("CPU", span: .lastHour) == "CPU, last hour")
    }

    /// What is read as a reading was read: a line that crosses the window's start is drawn from a value worked out
    /// there, between a spike just before the window and the reading after it, and that value, higher than any
    /// reading in the window, is never read out as the highest, nor its time.
    @Test func `the chart reads its highest from readings, not from where a line crosses its start`() {
        let window = DropdownSpan.lastHour.window(endingAt: VitalsFixture.now)
        // A reading every second but at the window's start itself, so the line crosses it between two readings.
        let points = (-60 ... 3599).filter { $0 != 0 }.map { second in
            let value = switch second {
            case -1: 0.95
            case 1: 0.1
            default: 0.3
            }
            return VitalPoint(time: window.start.addingTimeInterval(Double(second)), reading: .known(value))
        }
        let metric = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: 1, points: points)
        )
        // Drawn, the line starts at 52.5%, halfway from the spike to the reading after it.
        let start = metric.lines(in: window).first?.first
        #expect(start?.time == window.start)
        #expect(abs((start?.value ?? 0) - 0.525) < 1e-9)
        let spoken = VitalChart.spoken(
            [ChartSeries(label: "User", metric: metric, line: .solid)],
            window: window,
            formatter: formatter
        )
        // The highest reading is the first of the 30% ones, two seconds into the hour: 9:02 AM, not the 53% at it.
        #expect(spoken == "User, 30%, highest 30% at 9:02\u{202F}AM.")
    }

    // MARK: Memory

    /// The pressure before the system's first report is not a failure and not loading: "not reported yet".
    @Test(arguments: [
        (MemoryPressureState.notReadYet, "not reported yet"),
        (.normal, "Normal"),
        (.elevated, "Elevated"),
        (.high, "High"),
        (.noReading, "no reading right now"),
        (.unavailable(nil), "not available"),
        (.unavailable(.notSupportedBySystem), "not available on this version of macOS"),
    ])
    func `the pressure reads its level or the state in its place`(state: MemoryPressureState, value: String) {
        let readout = MemoryDropdownView.pressureReadout(state)
        #expect(DropdownSpoken.pressure(readout) == SpokenElement(label: "Pressure", value: value))
    }

    @Test func `the pressure before its first report shows a fixed text, not a skeleton`() {
        #expect(MemoryDropdownView.pressureReadout(.notReadYet).shown == .word("Not reported yet"))
    }

    @Test func `the bar of installed memory reads the whole, then each part`() {
        #expect(DropdownSpoken.memoryBar(DropdownSamples.memory, formatter: formatter) == SpokenElement(
            label: "Memory in use",
            value: "Of 24 gigabytes: App, 9.8 gigabytes, Wired, 3.1 gigabytes, Compressed, 1.7 gigabytes"
        ))
    }

    // MARK: Top users

    private func row(_ name: String, _ figure: Double) -> ProcessList.Row {
        ProcessList.Row(
            id: .process(ProcessKey(pid: 1, startMicroseconds: 1)),
            name: .known(ObservedString(name)),
            figure: figure,
            members: [],
            moreMembers: 0
        )
    }

    /// The figure, then what its bar is a share of; a figure above the whole alone; one that cannot be right as M1-11
    /// reads such a value, with no share.
    @Test func `a row reads its figure, then what its bar is a share of`() throws {
        let cpu = try #require(DropdownSamples.cpuUsers.rows.first)
        let usage = DropdownSamples.cpu.usage.currentValue(at: DropdownSamples.now)
        #expect(DropdownSpoken.row(cpu, measure: .cpu, whole: usage, formatter: formatter)
            == SpokenElement(label: "Xcode", value: "5%, 22% of CPU in use"))
        let memory = DropdownSamples.memory
        guard case let .known(list) = memory.topUsers, let first = list.rows.first else {
            Issue.record("the memory sample has top users")
            return
        }
        #expect(DropdownSpoken.row(
            first,
            measure: .memory,
            whole: memory.used.currentValue(at: memory.now),
            formatter: formatter
        ) == SpokenElement(label: "Xcode", value: "3.2 gigabytes, 22% of memory in use"))
        let spoken = { (item: ProcessList.Row, whole: Double?) in
            DropdownSpoken.row(item, measure: .cpu, whole: whole, formatter: formatter).value
        }
        #expect(spoken(row("big", 0.13), 0.1) == "13%", "above the whole: no share above 100%")
        #expect(spoken(row("bad", 1.5), 0.1) == "no valid reading")
        #expect(spoken(row("neg", -0.02), 0.1) == "no valid reading")
        #expect(spoken(row("none", 0.05), nil) == "5%")
    }

    /// A disk or power row reads its figure alone: it has no bar, so no share is read, whatever a caller hands over
    /// to compare with. One that cannot be right reads "no valid reading".
    @Test func `a disk or power row reads its figure and no share`() {
        let disk = { (figure: Double, whole: Double?) in
            DropdownSpoken.row(row("Photos", figure), measure: .disk, whole: whole, formatter: formatter)
        }
        #expect(disk(6_000_000, nil) == SpokenElement(label: "Photos", value: "6.0 megabytes per second"))
        #expect(disk(6_000_000, 24_000_000).value == "6.0 megabytes per second")
        #expect(disk(500, nil).value == "500 bytes per second")
        #expect(disk(0, nil).value == "0 bytes per second")
        #expect(disk(-1, nil).value == "no valid reading")
        let power = { (figure: Double, whole: Double?) in
            DropdownSpoken.row(row("Xcode", figure), measure: .power, whole: whole, formatter: formatter)
        }
        #expect(power(14.2, nil) == SpokenElement(label: "Xcode", value: "14.2 watts"))
        #expect(power(14.2, 30).value == "14.2 watts")
        #expect(power(0.04, nil).value == "less than 0.1 watts")
        #expect(power(0, nil).value == "0 watts")
        #expect(power(999.95, nil).value == "no valid reading")
        #expect(power(.nan, nil).value == "no valid reading")
        #expect(DropdownText.rowSpoken("14.2 watts", share: "50%", of: .power) == "14.2 watts")
        let rate = "6.0 megabytes per second"
        #expect(DropdownText.rowSpoken(rate, share: "25%", of: .disk) == rate)
    }

    /// What the two new lists are grouped and ranked by, beside "Top users": shown as written, read as written.
    /// Proposed words (views.md §6.5), not yet in the copy guide. The words are read as they are shown.
    @Test func `the detail of a disk or power list is read as it is shown`() {
        #expect(DropdownText.byAppDiskReadingAndWriting == "by app · reading and writing now")
        #expect(DropdownText.byAppPower == "by app · power")
        #expect(DropdownText.detail(of: .cpu) == "by app · share of CPU")
        #expect(DropdownText.detail(of: .memory) == "by app · memory in use")
        #expect(DropdownText.detail(of: .disk) == "by app · reading and writing now")
        #expect(DropdownText.detail(of: .power) == "by app · power")
    }

    @Test func `the chevron says whether it shows or hides the processes`() {
        #expect(DropdownSpoken.openButton(name: "Xcode", isOpen: false)
            == SpokenElement(label: "Show the processes behind Xcode"))
        #expect(DropdownSpoken.openButton(name: "Xcode", isOpen: true)
            == SpokenElement(label: "Hide the processes behind Xcode"))
    }

    /// Each line of what a list covers is a row and an element of its own (decision #33).
    @Test func `what a list covers reads a line at a time`() {
        #expect(DropdownSpoken.coverage(DropdownSamples.cpuUsers, formatter: formatter) == [
            SpokenElement(label: "Covers", value: "Your processes"),
            SpokenElement(label: "Could not be read", value: "214"),
        ])
        guard case let .known(states) = DropdownSamples.cpuStates.topUsers else {
            Issue.record("the states sample has a list")
            return
        }
        let all = ProcessList(
            measure: .cpu,
            rows: [],
            scope: .allProcesses,
            notReadable: 1450,
            unranked: 0,
            notInList: nil
        )
        #expect(DropdownSpoken.coverage(states, formatter: formatter).last
            == SpokenElement(label: "Not measured yet", value: "37"))
        #expect(DropdownSpoken.coverage(all, formatter: formatter) == [
            SpokenElement(label: "Covers", value: "All processes"),
            SpokenElement(label: "Could not be read", value: "1,450"),
        ])
    }

    @Test func `the CPU not in the list carries its explanation as a hint`() {
        #expect(DropdownSpoken.notInList(.known(0.07), formatter: formatter) == SpokenElement(
            label: "Not in this list",
            value: "7%",
            hint: "Some processes can't be measured, and some start and end between updates."
        ))
        #expect(DropdownSpoken.notInList(.unknown(.notReported), formatter: formatter).value == "no reading right now")
    }

    /// The patterns the elements are built from.
    @Test func `the patterns read as the copy guide writes them`() {
        #expect(DropdownText.rowSpoken("5%", share: "22%", of: .cpu) == "5%, 22% of CPU in use")
        #expect(DropdownText.rowSpoken("5%", share: nil, of: .cpu) == "5%")
        #expect(DropdownText.loadSpoken(["2.41"]) == "2.41")
        #expect(DropdownText.coreCount("12", isOne: false) == "12 cores")
        #expect(DropdownText.lastHourSpoken == "last hour")
    }
}
