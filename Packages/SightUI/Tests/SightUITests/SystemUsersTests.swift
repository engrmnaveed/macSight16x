// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The lists of the apps that use the most, the table, and the figures in them: how they are ranked, capped and
/// counted, and how a figure that is unknown or cannot be right is written (B16, F7; copy guide §5, §7).
struct SystemUsersTests {
    private let formatter = FixedRendering.formatter

    // MARK: Lists

    private func user(_ name: String, _ figure: Observed<Double>) -> SystemPanelUser {
        SystemPanelUser(
            id: SystemSamples.app(name),
            name: .known(ObservedString(name)),
            figure: figure
        )
    }

    @Test func `a panel lists at most three apps, the largest first`() {
        let list = SystemUserList(measure: .cpu, rows: [
            user("D", .known(0.01)), user("A", .known(0.09)), user("C", .known(0.04)), user("B", .known(0.05)),
        ])
        #expect(list.rows.count == SystemUserList.maximumRows)
        #expect(list.rows.map { ProcessList.shownName($0.name) } == ["A", "B", "C"])
    }

    @Test func `a figure that cannot be right or is not known comes last`() {
        let list = SystemUserList(measure: .cpu, rows: [
            user("Bad", .known(-1)), user("None", .unknown(.notReported)), user("Over", .known(2)),
            user("Good", .known(0.01)),
        ])
        #expect(list.rows.map { ProcessList.shownName($0.name) } == ["Good", "Bad", "None"])
    }

    @Test func `rows that tie are ordered by name, whatever order they come in`() {
        let rows = [user("Zed", .known(0.05)), user("Abe", .known(0.05)), user("Mia", .known(0.05))]
        let forward = SystemUserList(measure: .cpu, rows: rows)
        let backward = SystemUserList(measure: .cpu, rows: rows.reversed())
        #expect(forward == backward)
        #expect(forward.rows.map { ProcessList.shownName($0.name) } == ["Abe", "Mia", "Zed"])
    }

    @Test func `a list decoded keeps its order and its cap`() throws {
        let users = (0 ..< 5).map { user("App \($0)", .known(Double($0) / 10)) }
        let rows = try #require(String(bytes: JSONEncoder().encode(users), encoding: .utf8))
        let decoded = try JSONDecoder().decode(
            SystemUserList.self,
            from: Data("{\"measure\":\"cpu\",\"rows\":\(rows)}".utf8)
        )
        #expect(decoded.rows.map { ProcessList.shownName($0.name) } == ["App 4", "App 3", "App 2"])
        let list = SystemUserList(measure: .memory, rows: Array(users.prefix(2)))
        let again = try JSONDecoder().decode(SystemUserList.self, from: JSONEncoder().encode(list))
        #expect(again == list)
    }

    // MARK: The table

    private func tableRow(_ name: String, cpu: Observed<Double>, members: Int = 0) -> SystemTableRow {
        SystemTableRow(
            id: SystemSamples.app(name),
            name: .known(ObservedString(name)),
            processCount: members,
            cpu: cpu,
            memory: .known(1e9),
            power: .known(1),
            members: (0 ..< members).map { index in
                SystemProcess(
                    id: ProcessKey(pid: Int32(index + 100), startMicroseconds: 1),
                    name: .known(ObservedString("p\(index)")),
                    cpu: .known(0.01),
                    memory: .known(1e6),
                    power: .known(0.1)
                )
            },
            moreMembers: 0
        )
    }

    @Test func `the table shows five apps by CPU and counts the rest`() {
        let rows = (0 ..< 8).map { tableRow("App \($0)", cpu: .known(Double($0) / 100)) }
        let table = SystemTopUsers(rows: rows, moreApps: 30, scope: .yourProcesses, notReadable: 5)
        #expect(table.rows.count == 5)
        #expect(table.rows.first.map { ProcessList.shownName($0.name) } == "App 7")
        #expect(table.moreApps == 33)
    }

    @Test func `counts below zero are zero`() {
        let table = SystemTopUsers(rows: [], moreApps: -3, scope: .allProcesses, notReadable: -1)
        #expect(table.moreApps == 0)
        #expect(table.notReadable == 0)
    }

    @Test func `an app past four processes counts the rest and can open`() {
        let row = tableRow("Big", cpu: .known(0.1), members: 6)
        #expect(row.members.count == SystemTableRow.maximumMembers)
        #expect(row.moreMembers == 2)
        #expect(row.canOpen)
        #expect(!tableRow("Lone", cpu: .known(0.1)).canOpen)
    }

    @Test func `the table says how many more apps there are, in plain text`() {
        let model = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        #expect(model.moreApps == "33 more apps")
        let one = SystemTopUsers(rows: [], moreApps: 1, scope: .yourProcesses, notReadable: 0)
        #expect(SystemTableModel(.known(one), formatter: formatter).moreApps == "1 more app")
        let none = SystemTopUsers(rows: [], moreApps: 0, scope: .yourProcesses, notReadable: 0)
        #expect(SystemTableModel(.known(none), formatter: formatter).moreApps == nil)
    }

    @Test func `the table covers your processes and counts those it could not read`() throws {
        let model = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        let coverage = try #require(model.coverage)
        #expect(coverage.scope == SpokenElement(label: "Covers", value: "Your processes"))
        #expect(coverage.notReadable == SpokenElement(label: "Could not be read", value: "214"))
    }

    @Test func `the table before its first pass and where it cannot be read`() {
        if case .notRead = SystemTableModel(.unknown(.notReported), formatter: formatter).body {} else {
            Issue.record("not read yet")
        }
        if case .unavailable = SystemTableModel(.unknown(.notCovered), formatter: formatter).body {} else {
            Issue.record("unavailable")
        }
    }

    // MARK: Values that cannot be right

    @Test func `a watt figure is one decimal, and a power above none that rounds to none is under a tenth`() {
        let shown: [(Double, String)] = [
            (14.2, "14.2 W"), (1.4, "1.4 W"), (0, "0 W"), (0.04, "<0.1 W"), (0.05, "0.1 W"), (9.95, "10.0 W"),
            (999.9, "999.9 W"),
        ]
        for (watts, text) in shown {
            #expect(SystemFigure.power.written(watts, formatter: formatter)?.0 == .text(text), "\(watts)")
        }
        let spoken: [(Double, String)] = [
            (14.2, "14.2 watts"), (1.4, "1.4 watts"), (0, "0 watts"), (0.04, "less than 0.1 watts"),
            (999.9, "999.9 watts"),
        ]
        for (watts, words) in spoken {
            #expect(SystemFigure.power.written(watts, formatter: formatter)?.1 == words, "\(watts)")
        }
    }

    @Test(arguments: [-0.1, .nan, .infinity, 999.95, 1000, 1e9])
    func `a power that cannot be right is a dash, never a number`(watts: Double) {
        #expect(SystemFigure.power.written(watts, formatter: formatter) == nil)
        let readout = SystemFigure.power.readout(.known(watts), formatter: formatter)
        #expect(readout.shown == .invalid)
        #expect(readout.spoken == "no valid reading")
    }

    @Test func `a figure that is not known says so in words and is never zero`() {
        for figure in [SystemFigure.cpu, .memory, .diskRate, .power] {
            let none = figure.readout(.unknown(.notReported), formatter: formatter)
            #expect(none.shown == .word("No reading"))
            #expect(none.spoken == "no reading right now")
            let uncovered = figure.readout(.unknown(.notCovered), formatter: formatter)
            #expect(uncovered.shown == .word("Unavailable"))
        }
    }

    @Test func `figures are written as the rest of the interface writes them`() {
        #expect(SystemFigure.cpu.readout(.known(0.09), formatter: formatter).shown == .text("9%"))
        #expect(SystemFigure.cpu.readout(.known(0.004), formatter: formatter).shown == .text("<1%"))
        #expect(SystemFigure.cpu.readout(.known(1.5), formatter: formatter).shown == .invalid)
        let memory = SystemFigure.memory.readout(.known(3.2 * 1_073_741_824), formatter: formatter)
        #expect(memory.spoken == "3.2 gigabytes")
        #expect(SystemFigure.diskRate.readout(.known(11_000_000), formatter: formatter).spoken
            == "11 megabytes per second")
    }
}
