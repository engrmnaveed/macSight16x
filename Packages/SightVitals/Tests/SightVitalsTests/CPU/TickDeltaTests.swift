// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct TickDeltaTests {
    struct Step: Sendable, CustomTestStringConvertible {
        let old: UInt32
        let new: UInt32
        let expected: UInt64?

        var testDescription: String {
            "\(old) to \(new)"
        }
    }

    @Test(arguments: [
        Step(old: 0, new: 0, expected: 0),
        Step(old: 100, new: 250, expected: 150),
        Step(old: UInt32.max, new: 0, expected: 1),
        Step(old: UInt32.max - 9, new: 30, expected: 40),
        Step(old: 0, new: (1 << 31) - 1, expected: (1 << 31) - 1),
        Step(old: 0, new: 1 << 31, expected: nil),
        Step(old: 250, new: 100, expected: nil),
        Step(old: 1, new: 0, expected: nil),
    ])
    func `each counter steps forward modulo 2^32, and a step back is no step`(step: Step) {
        let old = CPUFixtures.ticks(0, step.old, 0, 0)
        let new = CPUFixtures.ticks(0, step.new, 0, 0)
        #expect(TickDelta(from: old, to: new)?.system == step.expected)
    }

    @Test func `one counter that went backwards spoils the core`() {
        let old = CPUFixtures.ticks(10, 10, 10, 10)
        #expect(TickDelta(from: old, to: CPUFixtures.ticks(20, 20, 20, 9)) == nil)
        #expect(TickDelta(from: old, to: CPUFixtures.ticks(20, 20, 9, 20)) == nil)
        #expect(TickDelta(from: old, to: CPUFixtures.ticks(9, 20, 20, 20)) == nil)
    }

    @Test func `busy is user, nice and system, and total adds idle`() {
        let delta = TickDelta(user: 1, system: 2, idle: 4, nice: 8)
        #expect(delta.busy == 11)
        #expect(delta.total == 15)
        #expect(delta + delta == TickDelta(user: 2, system: 4, idle: 8, nice: 16))
    }

    @Test func `an interval with no ticks has no shares`() {
        #expect(CPUShares(.zero) == nil)
    }

    @Test func `the sum of no cores, or of a core with no figure, is no figure`() {
        let delta = TickDelta(user: 1, system: 2, idle: 4, nice: 8)
        #expect(CPUUsage.sum([]) == nil)
        #expect(CPUUsage.sum([delta, nil]) == nil)
        #expect(CPUUsage.sum([delta, delta]) == delta + delta)
    }
}
