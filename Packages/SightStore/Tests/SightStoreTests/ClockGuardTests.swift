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
        #expect(drifted.jumped && !drifted.skewChanged, "store time left its course by 40 s; the skew stayed")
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

    /// What a new run of the app loads: store time and the skew, nothing of the monotonic clock.
    static func saved(_ state: ClockState) -> ClockState {
        ClockState(lastStoreTime: state.lastStoreTime, skew: state.skew)
    }

    @Test func `a correction in the first quarter hour after a start is followed onto clear history only`() {
        let before = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let lastTime = before.storeTime
        // The app starts a day later with the clock a year ahead: ahead of the last store time, so it is taken.
        let started = ClockGuard.step(Self.saved(before.state), now: Self.reading(lastTime + 86400 + Self.year, 30))
        #expect(started.storeTime == lastTime + 86400 + Self.year)
        #expect(started.jumped && started.settling)
        // Five minutes later the clock is set right. Moving back needs the history after it to be clear.
        let right = Self.reading(lastTime + 86400 + 300, 330)
        #expect(ClockGuard.backwardCandidate(started.state, now: right) == lastTime + 86400 + 300)
        let corrected = ClockGuard.step(started.state, now: right, wallIsClear: true)
        #expect(corrected.storeTime == lastTime + 86400 + 300)
        #expect(corrected.jumped)
        let refused = ClockGuard.step(started.state, now: right, wallIsClear: false)
        #expect(refused.storeTime == lastTime + 86400 + Self.year + 300)
        // After the quarter hour nothing is asked or followed.
        let later = Self.reading(lastTime - Self.year, 30 + 1200)
        #expect(ClockGuard.backwardCandidate(corrected.state, now: later) == nil)
        #expect(ClockGuard.step(corrected.state, now: later).storeTime == lastTime + 86400 + 300 + 900)
    }

    @Test func `at a start a wall clock behind the last store time is taken only onto clear history`() {
        let before = Self.saved(Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60).state)
        let lastTime = before.lastStoreTime ?? 0
        let behind = Self.reading(lastTime - 30 * 86400, 30)
        #expect(ClockGuard.backwardCandidate(before, now: behind) == lastTime - 30 * 86400)
        let kept = ClockGuard.step(before, now: behind, wallIsClear: false)
        #expect(kept.storeTime == lastTime)
        #expect(kept.state.skew == -30 * 86400)
        let taken = ClockGuard.step(before, now: behind, wallIsClear: true)
        #expect(taken.storeTime == lastTime - 30 * 86400)
        let ahead = Self.reading(lastTime + 3600, 30)
        #expect(ClockGuard.backwardCandidate(before, now: ahead) == nil)
        #expect(ClockGuard.step(before, now: ahead).storeTime == lastTime + 3600)
    }

    /// The reviewer's case: store time was left behind by a jump, and the app starts again ten days later, at a longer
    /// uptime than before, with the clock right. Nothing of the monotonic clock carries over, so store time takes it.
    @Test func `a start at a longer uptime takes a right clock`() {
        let before = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let jumped = ClockGuard.step(before.state, now: Self.reading(before.storeTime + 86400, 100 + 3600))
        #expect(jumped.storeTime == before.storeTime + 60)
        let right = Self.start + 10 * 86400
        let started = ClockGuard.step(Self.saved(jumped.state), now: Self.reading(right, 100 + 7200))
        #expect(started.storeTime == right)
        #expect(started.state.skew == 0)
        #expect(started.settling)
    }

    /// How far the clock is from right when the app is relaunched, and whether store time takes it.
    static let relaunches: [(offset: Double, takesWall: Bool)] = [
        (0, true), // The clock is right.
        (365 * 86400, true), // Set ahead and not corrected: taken, as at any start (residue 1).
        (-3 * 86400, false), // Set back over history: store time carries on from its last value.
    ]

    /// An app relaunch is a start like any other: ten minutes later, in the same boot, it decides by the start rule.
    @Test(arguments: 0 ..< relaunches.count)
    func `a relaunch decides by the start rule`(index: Int) {
        let (offset, takesWall) = Self.relaunches[index]
        let before = Self.saved(Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60).state)
        let lastTime = before.lastStoreTime ?? 0
        let now = Self.reading(lastTime + 600 + offset, 100 + 4200)
        #expect(ClockGuard.backwardCandidate(before, now: now) == (takesWall ? nil : now.wall.timeIntervalSince1970))
        let relaunched = ClockGuard.step(before, now: now)
        #expect(relaunched.storeTime == (takesWall ? now.wall.timeIntervalSince1970 : lastTime))
        #expect(relaunched.settling)
    }

    /// The clock is pushed a minute off before every pull, the way a hostile or broken time source could, with pulls
    /// half a minute apart, the closest they come. Absorbing drift never takes store time below its last value, and
    /// absorbs at most a minute for each hour of the run.
    @Test(arguments: [-60.0, 60.0])
    func `absorbing drift is capped at a minute an hour and never goes back`(push: Double) {
        let settled = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        var step = settled
        var wall = Self.start + 59 * 60
        var monotonic = 100 + 59 * 60.0
        for _ in 0 ..< 480 {
            monotonic += 30
            wall += 30 + push
            let next = ClockGuard.step(step.state, now: Self.reading(wall, monotonic))
            #expect(next.storeTime >= step.storeTime, "store time never goes back")
            let course = Self.start + (monotonic - 100)
            #expect(abs(next.storeTime - course) <= (monotonic - 100) / 60 + 1e-6, "a minute an hour at most")
            step = next
        }
    }

    /// A correction in the first quarter hour, of any size, and whether the history where it lands is clear.
    static let corrections: [(change: Double, clear: Bool)] = [(-50, true), (-50, false), (30, false), (-1, true)]

    /// The reviewer's case: a start 50 s ahead, corrected five minutes in. Inside the window the follow rule comes
    /// first, for a correction of any size: forward it is taken; back it is taken onto clear history only.
    @Test(arguments: 0 ..< corrections.count)
    func `a correction of any size in the first quarter hour is followed`(index: Int) {
        let (change, clear) = Self.corrections[index]
        let before = Self.saved(Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60).state)
        let lastTime = before.lastStoreTime ?? 0
        let started = ClockGuard.step(before, now: Self.reading(lastTime + 86400 + 50, 30))
        #expect(started.storeTime == lastTime + 86400 + 50)
        let kept = lastTime + 86400 + 50 + 300
        let now = Self.reading(kept + change, 330)
        #expect(ClockGuard.backwardCandidate(started.state, now: now) == (change < 0 ? kept + change : nil))
        let corrected = ClockGuard.step(started.state, now: now, wallIsClear: clear)
        #expect(corrected.storeTime == (change > 0 || clear ? kept + change : kept))
        #expect(corrected.settling)
    }

    /// A pull counts as a jump when store time leaves its monotonic course, or the skew changes, by more than two
    /// seconds; only a change of the skew means the sampler's earlier points no longer line up.
    @Test func `a change of more than two seconds is a jump`() {
        let settled = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 60)
        let next = 100 + 60 * 60.0
        let drift = ClockGuard.step(settled.state, now: Self.reading(Self.start + 60 * 60 + 1.5, next))
        #expect(!drift.jumped && !drift.skewChanged)
        let absorbed = ClockGuard.step(settled.state, now: Self.reading(Self.start + 60 * 60 + 5, next))
        #expect(absorbed.storeTime == Self.start + 60 * 60 + 5)
        #expect(absorbed.jumped && !absorbed.skewChanged, "store time left its course; the skew stayed")
        let fresh = Self.run(ClockState(), wall: Self.start, monotonic: 100, minutes: 2)
        let notAbsorbed = ClockGuard.step(fresh.state, now: Self.reading(Self.start + 120 + 5, 220))
        #expect(notAbsorbed.jumped && notAbsorbed.skewChanged, "the allowance was nearly empty")
    }
}
