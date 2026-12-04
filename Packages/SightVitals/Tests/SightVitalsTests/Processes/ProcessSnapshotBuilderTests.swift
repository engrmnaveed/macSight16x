// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Rates from two passes: known only for the same process across an interval with nothing between, never a zero or a
/// wrap when they cannot be known.
struct ProcessSnapshotBuilderTests {
    typealias Fixture = ProcessFixtures

    private func usage(_ snapshot: ProcessSnapshot, _ pid: Int32) throws -> ProcessUsage {
        try #require(snapshot.processes.first { $0.key.pid == pid })
    }

    @Test func `the first pass has memory and no rates`() throws {
        let current = Fixture.pass([Fixture.counters(
            10,
            cpuSeconds: 3,
            footprint: 1000,
            read: 5,
            written: 5,
            joules: 2
        )])
        let snapshot = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        let process = try usage(snapshot, 10)
        #expect(process.memory == .known(1000))
        for rate in [process.cpu, process.diskRead, process.diskWrite, process.energy] {
            #expect(rate == .unknown(.notReported))
        }
        #expect(snapshot.unattributedCPU == .unknown(.notReported))
    }

    @Test func `rates are each counter's change over the interval, in base units`() throws {
        let previous = Fixture.pass([Fixture.counters(10, cpuSeconds: 3, read: 1000, written: 2000, joules: 2)])
        let current = Fixture.pass([Fixture.counters(
            10,
            cpuSeconds: 7,
            footprint: 64,
            read: 3000,
            written: 2000,
            joules: 10
        )])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
        let process = try usage(snapshot, 10)
        #expect(process.cpu == .known(2)) // 4 s of CPU in 2 s: two cores
        #expect(process.diskRead == .known(1000))
        #expect(process.diskWrite == .known(0))
        #expect(process.energy == .known(4)) // 8 J in 2 s
        #expect(process.memory == .known(64))
        #expect(snapshot.time == Fixture.after(2).time)
    }

    @Test func `a reused pid starts a new history instead of a rate across two processes`() throws {
        let previous = Fixture.pass([Fixture.counters(10, start: Fixture.start, cpuSeconds: 50, joules: 50)])
        // The same pid, given to a process that started later, with smaller counters.
        let current = Fixture.pass([Fixture.counters(10, start: Fixture.start + 5_000_000, cpuSeconds: 1, joules: 1)])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
        let process = try usage(snapshot, 10)
        #expect(process.key.startMicroseconds == Fixture.start + 5_000_000)
        #expect(process.cpu == .unknown(.notReported))
        #expect(process.energy == .unknown(.notReported))
    }

    @Test func `a counter that went backwards is unknown, not a wrap, and the next pass measures from it`() throws {
        let first = Fixture.pass([Fixture.counters(10, cpuSeconds: 10, read: 5000, joules: 4)])
        let second = Fixture.pass([Fixture.counters(10, cpuSeconds: 12, read: 100, joules: 6)])
        let third = Fixture.pass([Fixture.counters(10, cpuSeconds: 13, read: 300, joules: 7)])
        let middle = Fixture.snapshot(previous: first, current: second, context: Fixture.after(2))
        let process = try usage(middle, 10)
        #expect(process.diskRead == .unknown(.notReported))
        #expect(process.cpu == .known(1))
        #expect(process.energy == .known(1))
        let last = Fixture.snapshot(previous: second, current: third, context: Fixture.after(2))
        #expect(try usage(last, 10).diskRead == .known(100))
    }

    @Test func `after a hole every rate is unknown`() throws {
        let previous = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 1)],
            ticks: Fixture.ticks(cores: 2, busy: 0, idle: 0)
        )
        let current = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 2)],
            ticks: Fixture.ticks(cores: 2, busy: 100, idle: 100)
        )
        let snapshot = Fixture.snapshot(
            previous: previous,
            current: current,
            context: Fixture.afterHole(2)
        )
        #expect(try usage(snapshot, 10).cpu == .unknown(.notReported))
        #expect(snapshot.unattributedCPU == .unknown(.notReported))
        #expect(snapshot.groups.allSatisfy { $0.cpu == .unknown(.notReported) })
    }

    @Test func `the snapshot says its scope and coverage`() {
        let current = ProcessPass(
            scope: .sameUser,
            processes: [Fixture.counters(10), Fixture.counters(11)],
            notReadable: 7,
            exited: 1,
            coreTicks: .unknown(.notReported),
            time: Fixture.time(0)
        )
        let snapshot = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        #expect(snapshot.scope == .sameUser)
        #expect(snapshot.coverage == ProcessCoverage(read: 2, notReadable: 7, exited: 1))
        #expect(snapshot.coverage.listed == 10)
        #expect(snapshot.processes.count == 2)
    }

    @Test func `processes are in key order whatever order they were read in`() {
        let current = Fixture.pass([
            Fixture.counters(30),
            Fixture.counters(10, start: Fixture.start + 1),
            Fixture.counters(10),
            Fixture.counters(20),
        ])
        let snapshot = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        #expect(snapshot.processes.map(\.key) == [
            Fixture.key(10),
            Fixture.key(10, start: Fixture.start + 1),
            Fixture.key(20),
            Fixture.key(30),
        ])
        #expect(snapshot.process(Fixture.key(20))?.key == Fixture.key(20))
        #expect(snapshot.process(Fixture.key(99)) == nil)
    }
}

/// A process that started between two passes did all its counting in the interval, so it has rates on the first
/// pass that sees it. One that started earlier and is seen for the first time does not.
struct ProcessFirstPassTests {
    typealias Fixture = ProcessFixtures

    @Test func `a process that starts between two passes has rates on the first pass that sees it`() throws {
        let previous = Fixture.pass([Fixture.counters(10)])
        let current = Fixture.pass([
            Fixture.counters(10),
            Fixture.counters(11, cpuSeconds: 1, read: 100, joules: 2, startedAt: 1),
        ])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
        let process = try #require(snapshot.process(Fixture.key(11)))
        #expect(process.cpu == .known(0.5))
        #expect(process.diskRead == .known(50))
        #expect(process.energy == .known(1))
    }

    @Test func `a process seen for the first time that started before the previous pass has no rates`() throws {
        let previous = Fixture.pass([Fixture.counters(10)])
        let current = Fixture.pass([Fixture.counters(10), Fixture.counters(11, cpuSeconds: 1, startedAt: -5)])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
        #expect(try #require(snapshot.process(Fixture.key(11))).cpu == .unknown(.notReported))
    }

    @Test func `after a hole a new process has no rates either`() throws {
        let previous = Fixture.pass([Fixture.counters(10)])
        let current = Fixture.pass([Fixture.counters(11, cpuSeconds: 1, startedAt: 1)])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.afterHole(2))
        #expect(try #require(snapshot.process(Fixture.key(11))).cpu == .unknown(.notReported))
    }

    @Test func `rates divide by the time between the two passes as they took it`() throws {
        // The sampler's context says 5 s, but the passes began 2 s apart: the second ran late.
        let previous = Fixture.pass([Fixture.counters(10, cpuSeconds: 1)], at: 10)
        let current = Fixture.pass([Fixture.counters(10, cpuSeconds: 2)], at: 12)
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(5))
        #expect(try #require(snapshot.process(Fixture.key(10))).cpu == .known(0.5))
    }

    @Test func `passes whose clock did not move forward have no rates`() throws {
        let previous = Fixture.pass([Fixture.counters(10, cpuSeconds: 1)], at: 12)
        let current = Fixture.pass([Fixture.counters(10, cpuSeconds: 2)], at: 12)
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(2))
        #expect(try #require(snapshot.process(Fixture.key(10))).cpu == .unknown(.notReported))
    }
}
