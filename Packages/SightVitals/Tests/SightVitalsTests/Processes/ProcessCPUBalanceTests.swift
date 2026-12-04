// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The machine's busy CPU time that the processes read do not account for.
struct ProcessCPUBalanceTests {
    typealias Fixture = ProcessFixtures

    /// Two passes 2 s apart on a four-core Mac whose cores were busy for `busyTicks` of every 200, and whose one
    /// readable process used `cpuSeconds` of CPU in that time.
    private func unattributed(busyTicks: UInt32, cpuSeconds: Double, context: SampleContext = Fixture.after(2))
        -> Observed<Double>
    {
        let previous = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 100)],
            ticks: Fixture.ticks(cores: 4, busy: 1000, idle: 1000)
        )
        let current = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 100 + cpuSeconds)],
            ticks: Fixture.ticks(cores: 4, busy: 1000 + busyTicks, idle: 1000 + 200 - busyTicks)
        )
        return ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: context).unattributedCPU
    }

    @Test func `it is the busy cores less the processes' cores`() throws {
        // Each core busy half the time: 2 cores busy. The process used 1 core.
        let value = try #require(Self.value(unattributed(busyTicks: 100, cpuSeconds: 2)))
        #expect(abs(value - 1) < 1e-9)
    }

    @Test func `a remainder just below zero is tick rounding and reads as zero`() {
        // 2 cores busy by the ticks, 2.015 by the process: -0.015 cores, within one tick on every core (0.02).
        #expect(unattributed(busyTicks: 100, cpuSeconds: 4.03) == .known(0))
    }

    @Test func `a remainder further below zero is unknown`() {
        #expect(unattributed(busyTicks: 100, cpuSeconds: 4.1) == .unknown(.notReported))
    }

    @Test func `the tolerance is one tick on every core`() {
        #expect(ProcessCPUBalance.tolerance(cores: 4, totalTicks: 800) == 0.02)
        #expect(ProcessCPUBalance.tolerance(cores: 15, totalTicks: 3000) == 0.075)
        #expect(ProcessCPUBalance.tolerance(cores: 4, totalTicks: 0) == 0)
    }

    @Test func `it is unknown on the first pass and after a hole`() {
        #expect(unattributed(busyTicks: 100, cpuSeconds: 1, context: Fixture.afterHole(2)) == .unknown(.notReported))
        let current = Fixture.pass([], ticks: Fixture.ticks(cores: 4, busy: 10, idle: 10))
        #expect(
            ProcessSnapshotBuilder.snapshot(previous: nil, current: current, context: Fixture.first).unattributedCPU
                == .unknown(.notReported)
        )
    }

    @Test func `it is unknown when ticks are missing, a core came or went, or a counter went backwards`() {
        let cases: [(Observed<[CPUTicks]>, Observed<[CPUTicks]>)] = [
            (.unknown(.notReported), Fixture.ticks(cores: 4, busy: 100, idle: 100)),
            (Fixture.ticks(cores: 4, busy: 0, idle: 0), .unknown(.notReported)),
            (Fixture.ticks(cores: 4, busy: 0, idle: 0), Fixture.ticks(cores: 5, busy: 100, idle: 100)),
            (Fixture.ticks(cores: 4, busy: 500, idle: 0), Fixture.ticks(cores: 4, busy: 100, idle: 100)),
            (Fixture.ticks(cores: 4, busy: 0, idle: 0), Fixture.ticks(cores: 4, busy: 0, idle: 0)),
            (.known([]), .known([])),
        ]
        for (old, new) in cases {
            let result = ProcessCPUBalance.unattributed(from: old, to: new, attributed: 0, isContinuous: true)
            #expect(result == .unknown(.notReported))
        }
    }

    @Test func `processes whose rate is unknown are not subtracted`() throws {
        // A new process used CPU too, but its rate is unknown, so its time stays in the remainder.
        let previous = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 0)],
            ticks: Fixture.ticks(cores: 2, busy: 0, idle: 0)
        )
        let current = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 1), Fixture.counters(11, cpuSeconds: 1)],
            ticks: Fixture.ticks(cores: 2, busy: 200, idle: 0)
        )
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: previous, current: current, context: Fixture.after(2))
        let value = try #require(Self.value(snapshot.unattributedCPU))
        #expect(abs(value - 1.5) < 1e-9) // 2 cores busy, 0.5 attributed to the process seen twice
    }

    static func value(_ observed: Observed<Double>) -> Double? {
        if case let .known(value) = observed {
            value
        } else {
            nil
        }
    }
}
