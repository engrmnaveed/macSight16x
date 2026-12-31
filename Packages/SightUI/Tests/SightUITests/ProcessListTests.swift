// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The top users' list (A7, decision #33): its limits, its order, what it keeps, and its coding.
@MainActor
struct ProcessListTests {
    private let formatter = FixedRendering.formatter

    private func row(
        _ pid: Int32,
        figure: Double,
        name: String? = nil,
        members: Int = 0,
        more: Int = 0
    ) -> ProcessList.Row {
        ProcessList.Row(
            id: .process(ProcessKey(pid: pid, startMicroseconds: 1)),
            name: .known(ObservedString(name ?? "p\(pid)")),
            figure: figure,
            members: (0 ..< members).map {
                ProcessList.Member(
                    id: ProcessKey(pid: 1000 + Int32($0), startMicroseconds: 1),
                    name: .unknown(.notReported),
                    figure: .unknown(.notReported)
                )
            },
            moreMembers: more
        )
    }

    private func list(_ measure: ProcessList.Measure, _ rows: [ProcessList.Row]) -> ProcessList {
        ProcessList(measure: measure, rows: rows, scope: .yourProcesses, notReadable: 0, unranked: 0, notInList: nil)
    }

    /// Top five (VIT-1, VIT-2), up to four processes under a row, and the rest counted; no count below zero.
    @Test func `a list keeps five rows and four processes a row, and counts the rest`() {
        let list = ProcessList(
            measure: .cpu,
            rows: (1 ... 7).map { row(Int32($0), figure: 0.1, members: $0 == 1 ? 6 : 0, more: $0 == 1 ? 3 : 0) },
            scope: .yourProcesses,
            notReadable: -4,
            unranked: -1,
            notInList: nil
        )
        #expect(list.rows.count == 5)
        #expect(list.rows[0].members.count == 4)
        #expect(list.rows[0].moreMembers == 5)
        #expect(list.rows[0].canOpen)
        #expect(!list.rows[1].canOpen, "a lone process has nothing to open")
        #expect(list.notReadable == 0)
        #expect(list.unranked == 0)
    }

    @Test func `decoding a list keeps the initializer's rules`() throws {
        let list = ProcessList(
            measure: .memory,
            rows: [row(1, figure: 5, members: 2)],
            scope: .yourProcesses,
            notReadable: 3,
            unranked: 1,
            notInList: nil
        )
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(list)) as? [String: Any])
        var rows = try #require(object["rows"] as? [[String: Any]])
        rows = Array(repeating: rows[0], count: 8)
        rows[0]["members"] = Array(repeating: (rows[0]["members"] as? [Any])?.first as Any, count: 9)
        object["rows"] = rows
        object["notReadable"] = -2
        let decoded = try JSONDecoder().decode(ProcessList.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.rows.count == 5)
        #expect(decoded.rows[0].members.count == 4)
        #expect(decoded.rows[0].moreMembers == 5)
        #expect(decoded.notReadable == 0)
    }

    /// Largest first; a figure that cannot be right goes last, so it is the first dropped past five; rows that tie
    /// by the name as shown, then apps before lone processes, then by pid.
    @Test func `rows are always in the same order, whatever order they come in`() throws {
        let app = ProcessList.Row(
            id: .app(ObservedString("/Applications/B.app")),
            name: .known(ObservedString("b")),
            figure: 0.1,
            members: [],
            moreMembers: 0
        )
        let given = [
            row(3, figure: 0.1, name: "b"), row(9, figure: .nan, name: "a"), row(1, figure: 0.2, name: "z"),
            row(2, figure: 0.1, name: "b"), app, row(5, figure: 0.1, name: "c"),
        ]
        let process = { (pid: Int32) in ProcessList.RowID.process(ProcessKey(pid: pid, startMicroseconds: 1)) }
        let expected = [process(1), app.id, process(2), process(3), process(5)]
        for order in [given, given.reversed(), [given[4], given[1], given[5], given[0], given[3], given[2]]] {
            #expect(list(.cpu, order).rows.map(\.id) == expected)
        }
        // A share above 100%, a figure below zero and one that is not a number go after every figure that can be
        // right, in order of their names among themselves.
        let wrong = list(.cpu, [
            row(1, figure: 1.5, name: "x"), row(2, figure: -1, name: "y"), row(3, figure: 0.01, name: "z"),
            row(4, figure: .nan, name: "w"),
        ])
        #expect(wrong.rows.map { ProcessList.shownName($0.name) } == ["z", "w", "x", "y"])
        // The same rows decoded in another order come out in the same order.
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(list(.memory, given))) as? [String: Any]
        )
        object["rows"] = try Array(#require(object["rows"] as? [Any]).reversed())
        let decoded = try JSONDecoder().decode(ProcessList.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.rows.map(\.id) == expected)
    }

    @Test func `the macOS row keeps its identity and order through coding`() throws {
        let name = ObservedString("macOS")
        let ids: [ProcessList.RowID] = [.macOS, .app(name), row(2, figure: 1).id]
        let rows = ids.reversed().map { id in
            ProcessList.Row(id: id, name: .known(name), figure: 1, members: [], moreMembers: 0)
        }
        let data = try JSONEncoder().encode(list(.power, rows))
        let decoded = try JSONDecoder().decode(ProcessList.self, from: data)
        #expect(decoded.rows.map(\.id) == ids)
        #expect(!ProcessList.RowID.macOS.precedes(.macOS))
        #expect(DropdownSpoken.row(rows[2], measure: .power, whole: nil, formatter: formatter).label == "macOS")
    }

    // MARK: Disk and power (M1-12, second part)

    private func jsonObject(_ list: ProcessList) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(list)) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> ProcessList {
        try JSONDecoder().decode(ProcessList.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Largest first for the two measures that have no whole; a figure that cannot be right goes last, in each unit:
    /// for a rate, below zero or not a number; for a power also one from 999.95 W up, which no process draws.
    @Test(arguments: [
        (ProcessList.Measure.disk, [-1.0, .nan, .infinity]),
        (.power, [-0.5, .nan, .infinity, 999.95, 5000]),
    ])
    func `a disk or power list ranks a figure that cannot be right last`(
        measure: ProcessList.Measure,
        wrong: [Double]
    ) {
        let right = [row(1, figure: 2, name: "b"), row(2, figure: 9, name: "c"), row(3, figure: 0, name: "a")]
        let bad = wrong.enumerated().map { row(Int32(10 + $0.offset), figure: $0.element, name: "A\($0.offset)") }
        for order in [right + bad, (right + bad).reversed()] {
            let ranked = list(measure, order).rows
            #expect(ranked.prefix(3).map { ProcessList.shownName($0.name) } == ["c", "b", "a"])
            #expect(ranked.count == 5)
        }
        // Past five rows the ones that cannot be right are the first dropped.
        let more = list(measure, bad + right + [row(4, figure: 1, name: "d"), row(5, figure: 3, name: "e")])
        #expect(more.rows.map { ProcessList.shownName($0.name) } == ["c", "e", "b", "d", "a"])
    }

    @Test func `disk figures are written as exact rates, never in the compact form`() {
        let disk = ProcessList.Measure.disk
        // The compact form, for a tile, would read "0 KB/s" and "<1 KB/s".
        for (rate, number, unit) in [(0.0, "0", "bytes/s"), (500, "500", "bytes/s"), (6_000_000, "6.0", "MB/s")] {
            guard case let .quantity(quantity) = disk.readout(.known(rate), formatter: formatter).shown else {
                Issue.record("\(rate) is a quantity")
                continue
            }
            #expect(quantity.number == number, "\(rate)")
            #expect(quantity.unit == unit, "\(rate)")
        }
        #expect(disk.readout(.known(0), formatter: formatter).spoken == "0 bytes per second")
        #expect(disk.readout(.known(500), formatter: formatter).spoken == "500 bytes per second")
        #expect(disk.readout(.known(6_000_000), formatter: formatter).spoken == "6.0 megabytes per second")
        #expect(disk.readout(.known(-1), formatter: formatter).shown == .invalid)
        #expect(disk.readout(.known(.nan), formatter: formatter).spoken == "no valid reading")
    }

    @Test func `power figures are written in watts, and one that cannot be right is a dash`() {
        let power = ProcessList.Measure.power
        let readout = power.readout(.known(14.2), formatter: formatter)
        #expect(readout == VitalReadout(shown: .text("14.2 W"), spoken: "14.2 watts"))
        #expect(power.readout(.known(0.04), formatter: formatter).shown == .text("<0.1 W"))
        #expect(power.readout(.known(0), formatter: formatter).shown == .text("0 W"))
        for wrong in [-0.1, .nan, .infinity, 999.95] {
            #expect(power.readout(.known(wrong), formatter: formatter).shown == .invalid, "\(wrong)")
        }
        #expect(power.readout(.unknown(.notReported), formatter: formatter).shown == .word("No reading"))
        #expect(power.readout(.unknown(.notCovered), formatter: formatter).shown == .word("Unavailable"))
    }

    /// There is no whole for a process's disk or power to be a share of, so no bar is drawn and no share is read,
    /// even when a caller hands over a figure to compare with.
    @Test func `a disk or power row has no bar`() {
        #expect(ProcessList.Measure.cpu.unit == .fraction)
        #expect(ProcessList.Measure.memory.unit == .memoryBytes)
        #expect(ProcessList.Measure.disk.unit == nil)
        #expect(ProcessList.Measure.power.unit == nil)
        #expect(RowBar(figure: 6e6, whole: 24e6, unit: ProcessList.Measure.disk.unit) == nil)
        #expect(RowBar(figure: 3, whole: 10, unit: ProcessList.Measure.power.unit) == nil)
        #expect(ProcessList.Measure.allCases.filter(\.drawsBar) == [.cpu, .memory])
    }

    /// Decision #33 (c): "Not in this list" is CPU only, so a list of disk or power never keeps one.
    @Test func `a disk or power list has no not in this list`() throws {
        for measure in [ProcessList.Measure.disk, .power] {
            let kept = ProcessList(
                measure: measure, rows: [row(1, figure: 1)], scope: .yourProcesses, notReadable: 0, unranked: 0,
                notInList: .known(5)
            )
            #expect(kept.notInList == nil)
            var object = try jsonObject(kept)
            let figure = try JSONEncoder().encode(Observed<Double>.known(5))
            object["notInList"] = try JSONSerialization.jsonObject(with: figure)
            let decoded = try decode(object)
            #expect(decoded.measure == measure)
            #expect(decoded.notInList == nil)
        }
    }

    @Test func `decoding a disk or power list keeps the initializer's rules`() throws {
        for measure in [ProcessList.Measure.disk, .power] {
            let source = list(measure, [row(1, figure: 1, members: 2)])
            var object = try jsonObject(source)
            var rows = try #require(object["rows"] as? [[String: Any]])
            rows = Array(repeating: rows[0], count: 7)
            rows[0]["figure"] = 7
            rows[0]["members"] = Array(repeating: (rows[0]["members"] as? [Any])?.first as Any, count: 9)
            object["rows"] = rows
            object["unranked"] = -3
            let decoded = try decode(object)
            #expect(decoded.measure == measure)
            #expect(decoded.rows.count == 5)
            #expect(decoded.rows[0].members.count == 4)
            #expect(decoded.rows[0].moreMembers == 5)
            #expect(decoded.unranked == 0)
        }
    }

    /// Decision #33 (c): only CPU has a figure that no listed process accounts for.
    @Test func `only a CPU list keeps what no listed process accounts for`() throws {
        let cpu = ProcessList(
            measure: .cpu,
            rows: [],
            scope: .yourProcesses,
            notReadable: 0,
            unranked: 0,
            notInList: .known(0.07)
        )
        #expect(cpu.notInList == .known(0.07))
        let memory = ProcessList(
            measure: .memory,
            rows: [],
            scope: .yourProcesses,
            notReadable: 0,
            unranked: 0,
            notInList: .known(5e9)
        )
        #expect(memory.notInList == nil)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(cpu)) as? [String: Any])
        object["measure"] = ProcessList.Measure.memory.rawValue
        let decoded = try JSONDecoder().decode(ProcessList.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.measure == .memory)
        #expect(decoded.notInList == nil)
    }
}
