// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

struct ClockGuardTests {
    static let start = 1_796_342_400.0

    /// Steps the guard once a minute for a while, both clocks moving together.
    static func run(
        _ state: ClockState,
        from wall: Double,
        monotonic: Double,
        minutes: Int,
        previous: ClockReading? = nil
    ) -> (ClockState, ClockReading) {
        var state = state
        var previous = previous
        var reading = ClockReading(wall: Date(timeIntervalSince1970: wall), monotonic: monotonic)
        for minute in 0 ..< minutes {
            reading = ClockReading(
                wall: Date(timeIntervalSince1970: wall + Double(minute * 60)),
                monotonic: monotonic + Double(minute * 60)
            )
            state = ClockGuard.step(state, now: reading, previous: previous, pulledThrough: nil).state
            previous = reading
        }
        return (state, reading)
    }

    @Test func `the reference follows the wall clock once the clocks have agreed for a day`() {
        let (early, _) = Self.run(ClockState(), from: Self.start, monotonic: 100, minutes: 23 * 60)
        #expect(early.reference == nil)
        let (state, last) = Self.run(ClockState(), from: Self.start, monotonic: 100, minutes: 24 * 60 + 2)
        #expect(state.reference == last.wall.timeIntervalSince1970)
    }

    @Test func `a jump forward is not trusted until it has stood for a day`() {
        let (settled, last) = Self.run(ClockState(), from: Self.start, monotonic: 100, minutes: 25 * 60)
        let before = settled.reference
        let year = 365 * 86400.0
        let (jumped, _) = Self.run(
            settled,
            from: last.wall.timeIntervalSince1970 + year,
            monotonic: last.monotonic + 60,
            minutes: 23 * 60,
            previous: last
        )
        #expect(jumped.reference.map { $0 < Self.start + year } == true)
        #expect(jumped.reference.map { $0 >= before ?? 0 } == true)
    }

    @Test func `a jump back is detected and drops the times seen after the new time`() {
        let (settled, last) = Self.run(ClockState(), from: Self.start, monotonic: 100, minutes: 3 * 60)
        let back = last.wall.addingTimeInterval(-7200)
        let step = ClockGuard.step(
            settled,
            now: ClockReading(wall: back, monotonic: last.monotonic + 60),
            previous: last,
            pulledThrough: Int64(last.wall.timeIntervalSince1970)
        )
        #expect(step.movedBack)
        #expect(step.state.checkpoints.allSatisfy { $0.wall <= back.timeIntervalSince1970 })
        #expect(step.state.agreeSince == last.monotonic + 60)
    }

    /// After a restart the monotonic clock starts again, so agreement starts again, but the time already vouched for
    /// by running carries over: a Mac restarted every night still has its history trimmed.
    @Test func `across restarts the reference follows times that stood for a day of running`() {
        var state = ClockState()
        var wall = Self.start
        var reached: [Double?] = []
        for night in 0 ..< 6 {
            let (next, last) = Self.run(state, from: wall, monotonic: 50, minutes: 10 * 60)
            state = next
            reached.append(state.reference)
            wall = last.wall.timeIntervalSince1970 + 14 * 3600
            #expect(state.checkpoints.count <= 26, "night \(night)")
        }
        #expect(reached[0] == nil)
        #expect(reached[1] == nil, "twenty hours of running vouch for nothing yet")
        #expect(
            reached[2].map { $0 > Self.start && $0 < Self.start + 10 * 3600 } == true,
            "thirty hours of running vouch for a time seen in the first night"
        )
        #expect(reached[5].map { $0 >= Self.start + 3 * 86400 } == true)
    }
}
