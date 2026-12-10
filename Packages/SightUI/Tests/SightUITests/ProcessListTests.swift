// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The top users' list (A7, decision #33): its limits, its order, what it keeps, and its coding.
@MainActor
struct ProcessListTests {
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
