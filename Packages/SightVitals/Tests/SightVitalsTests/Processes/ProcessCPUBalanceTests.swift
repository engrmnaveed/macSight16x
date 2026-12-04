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
        return Fixture.snapshot(previous: previous, current: current, context: context).unattributedCPU
    }

    @Test func `it is the busy cores less the processes' cores`() throws {
        // Each core busy half the time: 2 cores busy. The process used 1 core.
        let value = try #require(Self.value(unattributed(busyTicks: 100, cpuSeconds: 2)))
        #expect(abs(value - 1) < 1e-9)
    }

    @Test func `a remainder just below zero is tick rounding and reads as zero`() {
        // 2 cores busy by the ticks, 2.015 by the process: -0.015 cores, within one tick on every core (0.02).
        #expect(unattributed(busyTicks: 100, cpuSeconds: 4.03) == .known(0))
        // -0.07 cores: more than a tick on every core, within the shortfall measured for 4 cores (0.08).
        #expect(unattributed(busyTicks: 100, cpuSeconds: 4.14) == .known(0))
    }

    @Test func `a remainder further below zero is unknown`() {
        #expect(unattributed(busyTicks: 100, cpuSeconds: 4.2) == .unknown(.notReported))
    }

    @Test func `the tolerance is the larger of a tick on every core and the measured shortfall`() {
        // 2 s on 4 cores: a tick on every core is 0.02, the shortfall 0.08.
        #expect(abs(ProcessCPUBalance.tolerance(cores: 4, totalTicks: 800) - 0.08) < 1e-12)
        // 2 s on 15 cores: 0.075 and 0.30.
        #expect(abs(ProcessCPUBalance.tolerance(cores: 15, totalTicks: 3000) - 0.3) < 1e-12)
        // 0.2 s on 4 cores: a tick on every core, 0.2, is the larger.
        #expect(abs(ProcessCPUBalance.tolerance(cores: 4, totalTicks: 80) - 0.2) < 1e-12)
        #expect(ProcessCPUBalance.tolerance(cores: 4, totalTicks: 0) == 0)
    }

    @Test func `it is unknown on the first pass and after a hole`() {
        #expect(unattributed(busyTicks: 100, cpuSeconds: 1, context: Fixture.afterHole(2)) == .unknown(.notReported))
        let current = Fixture.pass([], ticks: Fixture.ticks(cores: 4, busy: 10, idle: 10))
        #expect(
            Fixture.snapshot(previous: nil, current: current, context: Fixture.first).unattributedCPU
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
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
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

/// The leftover holds only what no process read accounts for.
struct ProcessCPUBalanceNewProcessTests {
    typealias Fixture = ProcessFixtures

    @Test func `a process that started between two passes is not in the leftover`() throws {
        // 2 cores busy for 2 s. Process 10 used 1 s of CPU across both passes; process 11 started at 1 s and used 1 s.
        let previous = Fixture.pass([Fixture.counters(10)], ticks: Fixture.ticks(cores: 2, busy: 0, idle: 0))
        let current = Fixture.pass(
            [Fixture.counters(10, cpuSeconds: 1), Fixture.counters(11, cpuSeconds: 1, startedAt: 1)],
            ticks: Fixture.ticks(cores: 2, busy: 200, idle: 0)
        )
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(2))
        let value = try #require(ProcessCPUBalanceTests.value(snapshot.unattributedCPU))
        #expect(abs(value - 1) < 1e-9)
    }
}
