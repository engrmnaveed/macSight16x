// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightDemo
import Testing

struct DemoClockTests {
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    @Test func `reads the time it was given and only moves forward`() {
        let clock = DemoClock(start: Self.start)
        #expect(clock.now == Self.start)

        clock.advance(to: Self.start.addingTimeInterval(60))
        #expect(clock.now == Self.start.addingTimeInterval(60))

        clock.advance(to: Self.start)
        #expect(clock.now == Self.start.addingTimeInterval(60))
    }

    @Test func `a wait for a time already reached returns at once`() async {
        let clock = DemoClock(start: Self.start)
        #expect(await clock.wait(until: Self.start))
        #expect(await clock.wait(until: Self.start.addingTimeInterval(-1)))
    }

    @Test func `a wait returns once the clock reaches its time`() async {
        let clock = DemoClock(start: Self.start)
        let later = Self.start.addingTimeInterval(30)
        let waiting = Task { await clock.wait(until: later) }

        clock.advance(to: Self.start.addingTimeInterval(10))
        clock.advance(to: later)
        #expect(await waiting.value)
    }

    @Test func `finishing ends every wait for a time that has not come`() async {
        let clock = DemoClock(start: Self.start)
        let waiting = Task { await clock.wait(until: Self.start.addingTimeInterval(30)) }

        clock.finish()
        #expect(await waiting.value == false)
        #expect(clock.isFinished)
        #expect(await clock.wait(until: Self.start.addingTimeInterval(30)) == false)
        #expect(await clock.wait(until: Self.start))
    }

    @Test func `a finished clock no longer moves`() {
        let clock = DemoClock(start: Self.start)
        clock.finish()
        clock.advance(to: Self.start.addingTimeInterval(60))
        #expect(clock.now == Self.start)
    }

    @Test func `a cancelled wait returns false`() async {
        let clock = DemoClock(start: Self.start)
        let waiting = Task { await clock.wait(until: Self.start.addingTimeInterval(30)) }
        waiting.cancel()
        #expect(await waiting.value == false)
    }
}
