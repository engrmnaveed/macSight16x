// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import Synchronization
import Testing

/// A clock the test moves by hand, whose wall clock can be set back or forward like a Mac's.
final class ManualClock: SamplingClock {
    private struct Times {
        var wall: Date
        var continuous: Duration
        var wallReads = 0
    }

    private let times: Mutex<Times>

    init(wall: Date, continuous: Duration) {
        times = Mutex(Times(wall: wall, continuous: continuous))
    }

    func wallTime() -> Date {
        times.withLock { times in
            times.wallReads += 1
            return times.wall
        }
    }

    func continuousTime() -> Duration {
        times.withLock(\.continuous)
    }

    func sleep(until deadline: Duration, tolerance _: Duration) async throws {
        times.withLock { $0.continuous = max($0.continuous, deadline) }
    }

    var wallReads: Int {
        times.withLock(\.wallReads)
    }

    func advance(by elapsed: Duration, settingWallBy shift: TimeInterval = 0) {
        times.withLock { times in
            times.continuous += elapsed
            times.wall = times.wall.addingTimeInterval(elapsed.secondsValue + shift)
        }
    }
}

extension Duration {
    var secondsValue: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}

/// Stream time is the wall clock read once at the start plus the continuous time elapsed since.
struct StreamTimeTests {
    @Test func `a moment is the start's wall time plus the time elapsed on the continuous clock`() {
        let time = StreamTime(base: Fixture.start, origin: .seconds(1000))
        #expect(time.elapsed(at: .seconds(1012)) == .seconds(12))
        #expect(time.moment(at: .milliseconds(1_012_500)) == Fixture.at(12.5))
        #expect(time.moment(afterElapsed: .seconds(3)) == Fixture.at(3))
    }

    @Test func `a continuous time before the start is the start`() {
        let time = StreamTime(base: Fixture.start, origin: .seconds(1000))
        #expect(time.elapsed(at: .seconds(10)) == .zero)
        #expect(time.moment(at: .seconds(10)) == Fixture.start)
    }

    @Test func `a wall clock set back or forward after the start does not move the stream`() {
        let clock = ManualClock(wall: Fixture.start, continuous: .seconds(50))
        let time = StreamTime(reading: clock)
        var moments: [Date] = []
        for shift in [-3600.0, 0, 7200, -86400, 30] {
            clock.advance(by: .seconds(5), settingWallBy: shift)
            moments.append(time.moment(at: clock.continuousTime()))
        }
        #expect(moments == [5, 10, 15, 20, 25].map { Fixture.at($0) })
        #expect(clock.wallReads == 1)
    }

    @Test func `the moment keeps counting through a sleep, as the continuous clock does`() {
        let clock = ManualClock(wall: Fixture.start, continuous: .zero)
        let time = StreamTime(reading: clock)
        clock.advance(by: .seconds(3600))
        #expect(time.moment(at: clock.continuousTime()) == Fixture.at(3600))
    }
}
