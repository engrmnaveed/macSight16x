// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

struct ClockGuardTests {
    static let start = 1_796_342_400.0
    static let year = 365 * 86400.0

    /// Steps the guard once a minute, both clocks moving together, and returns the last step.
    static func run(
        _ state: ClockState,
        wall: Double,
        monotonic: Double,
        minutes: Int
    ) -> ClockGuard.Step {
        var step = ClockGuard.Step(state: state, storeTime: wall, jumped: false)
        for minute in 0 ..< minutes {
            let reading = ClockReading(
                wall: Date(timeIntervalSince1970: wall + Double(minute * 60)),
                monotonic: monotonic + Double(minute * 60)
            )
            step = ClockGuard.step(step.state, now: reading)
        }
        return step
    }

    static func reading(_ wall: Double, _ monotonic: Double) -> ClockReading {
        ClockReading(wall: Date(timeIntervalSince1970: wall), monotonic: monotonic)
    }

    @Test func `store time follows the wall clock while the two agree within a minute`() {
        let settled = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        #expect(settled.storeTime == Self.start + 59 * 60)
        let drifted = ClockGuard.step(settled.state, now: Self.reading(Self.start + 60 * 60 + 40, 100 + 60 * 60))
        #expect(drifted.storeTime == Self.start + 60 * 60 + 40)
        #expect(drifted.state.skew == 0)
        #expect(!drifted.jumped)
    }

    static let jumps: [Double] = [31_536_000, -31_536_000, -10800, 120]

    @Test(arguments: jumps)
    func `a jump of the wall clock after the first quarter hour leaves store time to the monotonic clock`(
        jump: Double
    ) {
        let settled = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let monotonic = 100 + 60 * 60.0
        let jumped = ClockGuard.step(settled.state, now: Self.reading(Self.start + 60 * 60 + jump, monotonic))
        #expect(jumped.storeTime == Self.start + 60 * 60)
        #expect(jumped.state.skew == jump)
        #expect(jumped.jumped)
        let after = ClockGuard.step(jumped.state, now: Self.reading(Self.start + 61 * 60 + jump, monotonic + 60))
        #expect(after.storeTime == Self.start + 61 * 60)
        #expect(!after.jumped, "the wall clock has not moved again")
    }

    @Test func `a correction in the first quarter hour after a restart is followed onto clear history only`() {
        let before = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let lastTime = before.storeTime
        // The Mac restarts a day later with its clock a year ahead: ahead of the last store time, so it is taken.
        let restarted = ClockGuard.step(before.state, now: Self.reading(lastTime + 86400 + Self.year, 30))
        #expect(restarted.storeTime == lastTime + 86400 + Self.year)
        #expect(restarted.jumped && restarted.settling)
        // Five minutes later the clock is set right. Moving back needs the history after it to be clear.
        let right = Self.reading(lastTime + 86400 + 300, 330)
        #expect(ClockGuard.backwardCandidate(restarted.state, now: right) == lastTime + 86400 + 300)
        let corrected = ClockGuard.step(restarted.state, now: right, wallIsClear: true)
        #expect(corrected.storeTime == lastTime + 86400 + 300)
        let refused = ClockGuard.step(restarted.state, now: right, wallIsClear: false)
        #expect(refused.storeTime == lastTime + 86400 + Self.year + 300)
        // After the quarter hour nothing is asked or followed.
        let later = Self.reading(lastTime - Self.year, 30 + 1200)
        #expect(ClockGuard.backwardCandidate(corrected.state, now: later) == nil)
        #expect(ClockGuard.step(corrected.state, now: later).storeTime == lastTime + 86400 + 300 + 900)
    }

    @Test func `at a restart a wall clock behind the last store time is taken only onto clear history`() {
        let before = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let behind = Self.reading(before.storeTime - 30 * 86400, 30)
        #expect(ClockGuard.backwardCandidate(before.state, now: behind) == before.storeTime - 30 * 86400)
        let kept = ClockGuard.step(before.state, now: behind, wallIsClear: false)
        #expect(kept.storeTime == before.storeTime)
        #expect(kept.state.skew == -30 * 86400)
        let taken = ClockGuard.step(before.state, now: behind, wallIsClear: true)
        #expect(taken.storeTime == before.storeTime - 30 * 86400)
        let ahead = Self.reading(before.storeTime + 3600, 30)
        #expect(ClockGuard.backwardCandidate(before.state, now: ahead) == nil)
        #expect(ClockGuard.step(before.state, now: ahead).storeTime == before.storeTime + 3600)
    }

    @Test func `a relaunch in the same boot carries store time on by the monotonic clock`() {
        let before = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let jumped = ClockGuard.step(before.state, now: Self.reading(before.storeTime + Self.year, 100 + 3600))
        // The app quits and starts again ten minutes later, in the same boot: the monotonic clock goes on.
        let relaunched = ClockGuard.step(
            jumped.state,
            now: Self.reading(before.storeTime + Self.year + 600, 100 + 4200)
        )
        #expect(relaunched.storeTime == before.storeTime + 660)
        #expect(!relaunched.jumped)
    }
}
