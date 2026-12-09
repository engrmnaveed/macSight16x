// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// CPU times from `proc_pid_rusage` are Mach time units; on Apple silicon a unit is 125/3 ns.
struct MachTimebaseTests {
    @Test func `on Apple silicon 24 million units are one second`() throws {
        let timebase = try #require(MachTimebase(numerator: 125, denominator: 3))
        #expect(timebase.nanoseconds(24_000_000) == 1_000_000_000)
        #expect(timebase.nanoseconds(3) == 125)
        #expect(timebase.nanoseconds(1) == 41)
    }

    @Test func `a ratio of one changes nothing`() throws {
        let timebase = try #require(MachTimebase(numerator: 1, denominator: 1))
        #expect(timebase.nanoseconds(123_456_789) == 123_456_789)
    }

    @Test func `a time too large to hold is the largest value`() throws {
        let timebase = try #require(MachTimebase(numerator: 125, denominator: 3))
        #expect(timebase.nanoseconds(.max) == .max)
        #expect(timebase.nanoseconds(.max / 125 * 3) < .max)
    }

    @Test func `a ratio with a zero part is refused`() {
        #expect(MachTimebase(numerator: 0, denominator: 3) == nil)
        #expect(MachTimebase(numerator: 125, denominator: 0) == nil)
    }

    @Test func `this Mac has a ratio`() {
        #expect(MachTimebase.current != nil)
    }
}
