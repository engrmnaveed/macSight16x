// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The top of a list: largest known figure first, a stable order on ties, and unknown figures counted, not ranked.
struct ProcessRankingTests {
    typealias Fixture = ProcessFixtures

    /// A snapshot two passes long, in which each pid used the given CPU seconds over one second.
    private func snapshot(_ cpu: [(pid: Int32, seconds: Double)], new: [Int32] = []) -> ProcessSnapshot {
        let previous = Fixture.pass(cpu.map { Fixture.counters($0.pid) })
        let current = Fixture
            .pass(cpu.map { Fixture.counters($0.pid, cpuSeconds: $0.seconds, footprint: UInt64($0.pid)) }
                + new.map { Fixture.counters($0, cpuSeconds: 9) })
        return ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(1))
    }

    @Test func `the largest figures come first, as many as asked for`() {
        let ranking = snapshot([(1, 0.1), (2, 0.9), (3, 0.5), (4, 0.7)]).topProcesses(3, by: .cpu)
        #expect(ranking.entries.map(\.key.pid) == [2, 4, 3])
        #expect(ranking.unranked == 0)
    }

    @Test func `equal figures are ordered by pid and start time, whatever order they arrive in`() {
        let forward = snapshot([(5, 0.5), (3, 0.5), (9, 0.5), (1, 0.8)]).topProcesses(4, by: .cpu)
        let backward = snapshot([(9, 0.5), (1, 0.8), (3, 0.5), (5, 0.5)]).topProcesses(4, by: .cpu)
        #expect(forward.entries.map(\.key.pid) == [1, 3, 5, 9])
        #expect(backward.entries.map(\.key.pid) == [1, 3, 5, 9])
        let sameStart = ProcessRanking<ProcessUsage>.top(
            2,
            of: [Fixture.key(7, start: 2), Fixture.key(7, start: 1)].map(Self.idle),
            value: \.cpu,
            order: \.key
        )
        #expect(sameStart.entries.map(\.key.startMicroseconds) == [1, 2])
    }

    @Test func `a process with no known figure is counted and not ranked`() {
        let ranking = snapshot([(1, 0.1), (2, 0.2)], new: [3, 4]).topProcesses(5, by: .cpu)
        #expect(ranking.entries.map(\.key.pid) == [2, 1])
        #expect(ranking.unranked == 2)
        // Memory is known for every process read, the new ones too.
        #expect(snapshot([(1, 0.1)], new: [3]).topProcesses(5, by: .memory).unranked == 0)
    }

    @Test func `asking for more than there are, or for none, is safe`() {
        let current = snapshot([(1, 0.1), (2, 0.2)])
        #expect(current.topProcesses(10, by: .cpu).entries.count == 2)
        #expect(current.topProcesses(0, by: .cpu).entries.isEmpty)
        #expect(current.topProcesses(-1, by: .cpu).entries.isEmpty)
    }

    @Test func `disk is reads and writes together, and unknown when either is`() {
        let previous = Fixture.pass([Fixture.counters(1), Fixture.counters(2), Fixture.counters(3)])
        let current = Fixture.pass([
            Fixture.counters(1, read: 100, written: 100),
            Fixture.counters(2, read: 300),
            Fixture.counters(3, start: Fixture.start + 1, read: 900),
        ])
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(1))
        let ranking = snapshot.topProcesses(5, by: .disk)
        #expect(ranking.entries.map(\.key.pid) == [2, 1])
        #expect(ranking.entries.map { $0.value(of: .disk) } == [.known(300), .known(200)])
        #expect(ranking.unranked == 1)
    }

    @Test func `groups are ranked too, ties by their first member`() {
        let previous = Fixture.pass([Fixture.counters(4), Fixture.counters(2), Fixture.counters(3)])
        let current = Fixture.pass([
            Fixture.counters(4, cpuSeconds: 1),
            Fixture.counters(2, cpuSeconds: 1),
            Fixture.counters(3, cpuSeconds: 2),
        ])
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(1))
        let ranking = snapshot.topGroups(3, by: .cpu)
        #expect(ranking.entries.map(\.id) == [
            .process(Fixture.key(3)),
            .process(Fixture.key(2)),
            .process(Fixture.key(4)),
        ])
    }

    private static func idle(_ key: ProcessKey) -> ProcessUsage {
        ProcessUsage(
            key: key,
            name: .known(ObservedString("idle")),
            path: .unknown(.notReported),
            app: nil,
            cpu: .known(0),
            memory: .known(0),
            diskRead: .known(0),
            diskWrite: .known(0),
            energy: .known(0)
        )
    }
}
