// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightSampling
import Testing

/// The order of one look's process events: ancestors first, exits included, and the old holder of a pid before the
/// new one.
struct AncestorOrderTests {
    static func record(_ key: ProcessKey, parent: ProcessKey?, exit: Bool = false) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .sampling,
            parent: parent.map { .known($0) } ?? .unknown(.notReported),
            ownerUserID: .known(Fixture.person),
            executablePath: Fixture.path("example-tool"),
            name: .known(ObservedString("example-tool")),
            signing: .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notCovered),
            firstSeen: Fixture.at(0),
            lastSeen: Fixture.at(0),
            exit: exit ? ProcessExit(time: Fixture.at(5), isExact: false) : nil
        )
    }

    /// Orders events, following the parents of these records.
    static func ordered(_ events: [ProcessEvent], records: [ObservedProcess]) -> [String] {
        let parents = Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0.parent) })
        return AncestorOrder.ordered(events) { key in
            if case let .known(parent)? = parents[key] {
                return parent
            }
            return nil
        }.map(\.summary)
    }

    static let shell = Fixture.key(10, started: 1)
    static let tool = Fixture.key(11, started: 2)
    static let child = Fixture.key(12, started: 3)
    static let other = Fixture.key(20, started: 4)

    static let records = [
        record(shell, parent: Fixture.launchd), record(tool, parent: shell), record(child, parent: tool),
        record(other, parent: Fixture.launchd),
    ]

    @Test func `a child reported before its parent is moved after it`() {
        let events: [ProcessEvent] = [
            .appeared(Self.records[2]), .appeared(Self.records[3]), .changed(Self.records[0]),
        ]
        #expect(Self.ordered(events, records: Self.records) == ["appeared 20", "changed 10", "appeared 12"])
    }

    @Test func `exits too: a parent's exit before its children's`() {
        let exits = Self.records.prefix(3).map { ProcessEvent.exited(Self.record($0.key, parent: nil, exit: true)) }
        #expect(Self.ordered(exits.reversed(), records: Self.records) == ["exited 10", "exited 11", "exited 12"])
    }

    @Test func `an ancestor with no event in the look still links its descendants`() {
        // The tool has no event: the shell's change still comes before the child's report.
        let events: [ProcessEvent] = [.appeared(Self.records[2]), .changed(Self.records[0])]
        #expect(Self.ordered(events, records: Self.records) == ["changed 10", "appeared 12"])
    }

    @Test func `the old holder of a pid exits before the new holder is reported`() {
        let reused = Fixture.key(12, started: 9)
        let newcomer = Self.record(reused, parent: Fixture.launchd)
        let old = Self.record(Self.child, parent: Self.tool, exit: true)
        let events: [ProcessEvent] = [.appeared(newcomer), .exited(old)]
        #expect(Self.ordered(events, records: Self.records + [newcomer]) == ["exited 12", "appeared 12"])
    }

    @Test func `otherwise the order given is kept`() {
        let events: [ProcessEvent] = [.appeared(Self.records[3]), .appeared(Self.records[0])]
        #expect(Self.ordered(events, records: Self.records) == ["appeared 20", "appeared 10"])
        #expect(Self.ordered(events.reversed(), records: Self.records) == ["appeared 10", "appeared 20"])
    }

    @Test func `events with no process keep their place in front`() throws {
        let gap = try #require(ObservationGap(from: Fixture.at(0), to: Fixture.at(5), reason: .fellBehind))
        let events: [ProcessEvent] = [.appeared(Self.records[1]), .gap(gap), .appeared(Self.records[0])]
        #expect(Self.ordered(events, records: Self.records) == ["gap fellBehind", "appeared 10", "appeared 11"])
    }

    @Test func `a loop in bad records ends, and every event is kept`() {
        let first = Self.record(Fixture.key(30), parent: Fixture.key(31))
        let second = Self.record(Fixture.key(31), parent: Fixture.key(30))
        let order = Self.ordered([.appeared(first), .appeared(second)], records: [first, second])
        #expect(Set(order) == ["appeared 30", "appeared 31"])
        let alone = Self.record(Fixture.key(32), parent: Fixture.key(32))
        #expect(Self.ordered([.appeared(alone)], records: [alone]) == ["appeared 32"])
    }

    @Test func `a chain twenty thousand deep, given leaves first, comes out root first in linear time`() {
        var records: [ObservedProcess] = []
        var parent: ProcessKey? = Fixture.launchd
        for index in 0 ..< 20000 {
            let key = Fixture.key(Int32(100 + index), started: Int64(index + 1))
            records.append(Self.record(key, parent: parent))
            parent = key
        }
        var order: [String] = []
        // Processor time, not the wall clock: a busy machine makes the work wait, and waiting is not its cost (M0-23).
        let took = processorTime {
            order = Self.ordered(records.reversed().map { .appeared($0) }, records: records)
        }
        #expect(took < .seconds(5))
        #expect(order.first == "appeared 100")
        #expect(order.last == "appeared 20099")
    }
}
