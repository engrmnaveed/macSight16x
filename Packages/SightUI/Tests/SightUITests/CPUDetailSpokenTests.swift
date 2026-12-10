// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads on the CPU detail, and the words it adds, pinned word for word (plan §8, §9; copy guide §5).
/// Whether each view attaches its words, Tab's order and the focus are for the accessibility pass (M1-17).
struct CPUDetailSpokenTests {
    private let formatter = FixedRendering.formatter
    /// The narrow no-break space the system puts before "AM" and "PM".
    private let nnbsp = "\u{202F}"

    private func model(_ detail: CPUDetail = CPUDetailSamples.detail()) -> CPUDetailModel {
        CPUDetailModel(detail, formatter: formatter)
    }

    // MARK: The words B17 adds

    @Test func `the words B17 adds`() {
        #expect(CPUDetailText.ofCores("12", isOne: false) == "of 12 cores")
        #expect(CPUDetailText.ofCores("1", isOne: true) == "of 1 core")
        #expect(CPUDetailText.peak("71%", at: "9:14\(nnbsp)AM") == "Peak 71% at 9:14\(nnbsp)AM")
        #expect(CPUDetailText
            .peak("71%", onAnotherDay: "yesterday at 9:14\(nnbsp)AM") == "Peak 71% yesterday at 9:14\(nnbsp)AM")
        #expect(CPUDetailText
            .peak("71%", onAnotherDay: "Dec 3 at 9:14\(nnbsp)AM") == "Peak 71% Dec 3 at 9:14\(nnbsp)AM")
    }

    /// The words the plan lists for B17 that are not new: the dropdown's, the overview's and the shell's.
    @Test func `the words B17 shares are the ones the guide has`() {
        #expect([
            DropdownText.user,
            DropdownText.system,
            DropdownText.cores,
            DropdownText.loadAverage,
            DropdownText.uptime,
        ] == ["User", "System", "Cores", "Load average", "Uptime"])
        #expect(SystemText.topUsersTitle == "Top users right now, by app")
        #expect([SystemText.appColumn, SystemText.processesColumn, SystemText.cpuColumn, SystemText.power]
            == ["App", "Processes", "CPU", "Power"])
        #expect(SystemText.pid("47102") == "PID 47102")
        #expect(WindowText.cpuTitle == "CPU")
        #expect(WindowText.back(to: "System") == "Back to System")
    }

    // MARK: The block

    /// The big number and its second line are one heading, as the dropdown's header is (copy guide §5: "23%, 12
    /// cores").
    @Test func `the big number reads as one heading`() {
        #expect(model().now.heading == SpokenElement(label: "CPU", value: "23%, 12 cores"))
        #expect(model(CPUDetailSamples.veryLittle).now.heading == SpokenElement(label: "CPU", value: "4%, 8 cores"))
    }

    @Test func `a heading without a core count is the number alone`() {
        let calm = CPUDetailSamples.detail()
        let detail = CPUDetail(
            now: calm.now, range: .lastHour, usage: calm.usage, user: calm.user, system: calm.system,
            cores: calm.cores, loadAverages: calm.loadAverages, coreCount: .known(0), bootTime: calm.bootTime,
            topUsers: nil
        )
        #expect(model(detail).now.heading == SpokenElement(label: "CPU", value: "23%"))
    }

    @Test func `the rows read a label and a value each`() {
        let now = model().now
        #expect(now.userSpoken == SpokenElement(label: "User", value: "17%"))
        #expect(now.systemSpoken == SpokenElement(label: "System", value: "6%"))
        #expect(now.loadSpoken == SpokenElement(
            label: "Load average",
            value: "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes"
        ))
        #expect(now.uptimeSpoken == SpokenElement(label: "Uptime", value: "6 days"))
    }

    /// A state without a value is read as the dropdowns read it, and never as zero.
    @Test func `the states of a value are read in words`() {
        let loading = model(CPUDetailSamples.loading).now
        #expect(loading.heading == SpokenElement(label: "CPU", value: "not read yet"))
        #expect(loading.userSpoken == SpokenElement(label: "User", value: "not read yet"))
        #expect(loading.loadSpoken == SpokenElement(label: "Load average", value: "not read yet"))
        #expect(loading.uptimeSpoken == SpokenElement(label: "Uptime", value: "not read yet"))
        let unavailable = model(CPUDetailSamples.unavailable).now
        #expect(unavailable.heading == SpokenElement(label: "CPU", value: "not available on this version of macOS"))
        #expect(unavailable.userSpoken == SpokenElement(
            label: "User",
            value: "not available on this version of macOS"
        ))
        #expect(unavailable.loadSpoken == SpokenElement(
            label: "Load average",
            value: "not available on this version of macOS"
        ))
        #expect(unavailable.uptimeSpoken == SpokenElement(label: "Uptime", value: "6 days"))
    }

    // MARK: The cores

    @Test func `the cores read as one element, with those that have no reading counted`() {
        #expect(model().cores.spoken == SpokenElement(label: "Cores", value: "12 cores, from 6% to 44%"))
        #expect(model(CPUDetailSamples.veryMuch).cores.spoken == SpokenElement(
            label: "Cores",
            value: "32 cores, from 8% to 59%, 1 with no reading"
        ))
        #expect(model(CPUDetailSamples.veryLittle).cores.spoken == SpokenElement(
            label: "Cores",
            value: "8 cores, from 1% to 7%"
        ))
    }

    // MARK: The chart

    /// The chart is one element: its name and range, then each line's value and highest point, then the breaks.
    @Test func `the chart reads each line's value and highest point`() {
        let spoken = model().history.spoken
        #expect(spoken.label == "CPU, last hour")
        #expect(spoken.value == "User, 17%, highest 59% at 9:14\(nnbsp)AM. System, 6%, highest 12% at 9:14\(nnbsp)AM.")
    }

    @Test func `over a week the chart reads the day of a peak and its breaks`() {
        let spoken = model(CPUDetailSamples.detail(.last7Days)).history.spoken
        #expect(spoken.label == "CPU, last 7 days")
        #expect(spoken.value.hasSuffix("No readings from 1:10\(nnbsp)AM to 6:55\(nnbsp)AM."))
        #expect(spoken.value.contains("highest"))
    }

    /// A line that cannot be read says why, in the source's words, in place of a value.
    @Test func `an unavailable chart reads the cause`() {
        let spoken = model(CPUDetailSamples.unavailable).history.spoken
        #expect(spoken.label == "CPU, last hour")
        #expect(spoken.value == "User, not available on this version of macOS. "
            + "System, not available on this version of macOS.")
    }

    @Test func `the chart's title for Audio Graphs is its name and range`() {
        #expect(model().history.audio.title == "CPU, last hour")
        #expect(model(CPUDetailSamples.detail(.last24Hours)).history.audio.title == "CPU, last 24 hours")
    }

    /// A key is hidden from VoiceOver (the chart names its lines); what it says in its place for an unavailable line is
    /// the chart's value.
    @Test func `a key reads its state when its line cannot be drawn`() {
        let keys = model(CPUDetailSamples.unavailable).history.keys
        #expect(keys.map(\.state) == [.unavailable(.notSupportedBySystem), .unavailable(.notSupportedBySystem)])
        #expect(keys[0].state.spoken("User") == "User, not available on this version of macOS")
    }

    // MARK: The table

    @Test func `a row of the table reads its processes and each figure it draws, and the share its bar shows`() throws {
        let table = try #require(model().table)
        guard case let .rows(rows) = table.body else {
            Issue.record("no rows")
            return
        }
        #expect(rows[0].spoken == SpokenElement(
            label: "Claude Code",
            value: "4 processes, CPU 9%, 39% of CPU in use, power 2.4 watts"
        ))
        #expect(rows[3].spoken == SpokenElement(
            label: "macOS",
            value: "212 processes, CPU 3%, 13% of CPU in use, power 0.7 watts"
        ))
        #expect(rows[4].spoken.value == "5 processes, CPU 1%, 4% of CPU in use, power 0.3 watts")
    }

    /// What is drawn is what is read: the CPU detail's table draws no memory, so a row and a process do not read it,
    /// and the overview's still do.
    @Test func `the CPU detail does not read a memory column it does not draw`() throws {
        let table = try #require(model().table)
        guard case let .rows(rows) = table.body else {
            Issue.record("no rows")
            return
        }
        #expect(!rows.contains { $0.spoken.value.contains("memory") })
        let process = try #require(rows[0].members.first)
        #expect(process.spoken(showsPID: true) == SpokenElement(
            label: "node",
            value: "PID 47102, CPU 6%, power 1.6 watts"
        ))
        #expect(process.spoken(showsPID: false) == SpokenElement(label: "node", value: "CPU 6%, power 1.6 watts"))
        // The overview's table reads what it always read.
        let overview = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        guard case let .rows(overviewRows) = overview.body else {
            Issue.record("no rows")
            return
        }
        #expect(overviewRows[0].spoken.value == "4 processes, CPU 9%, memory 1.4 gigabytes, power 2.4 watts")
        #expect(overviewRows[0].members[0].spoken(showsPID: true).value
            == "PID 47102, CPU 6%, memory 782 megabytes, power 1.6 watts")
    }

    /// A figure above the whole is read alone: never a share above 100%.
    @Test func `a figure above the CPU in use is read without a share`() {
        let users = SystemTopUsers(
            rows: [SystemSamples.row("Big", processes: 2, cpu: 0.3, memory: 1, power: 1)],
            moreApps: 0, scope: .yourProcesses, notReadable: 0
        )
        let table = SystemTableModel(.known(users), formatter: formatter, kind: .cpuDetail(inUse: 0.1))
        guard case let .rows(rows) = table.body else {
            Issue.record("no rows")
            return
        }
        #expect(rows[0].spoken.value == "2 processes, CPU 30%, power 1.0 watts")
    }
}
