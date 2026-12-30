// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the store keeps about time. Only store time and the skew are saved; the rest lives for one run of the app.
struct ClockState: Sendable, Equatable {
    /// Store time at the last pull, in Unix seconds. Saved.
    var lastStoreTime: Double?

    /// Wall clock minus store time at the last pull. Zero unless the wall clock jumped and store time did not follow.
    /// Saved, for reads.
    var skew: Double = 0

    /// Store time minus the monotonic clock. `nil` until the first step of a run: that step is a start.
    var anchor: Double?

    /// The monotonic clock at the last pull of this run.
    var lastMonotonic: Double?

    /// The monotonic clock when this run started, or `nil` on the first run ever: it has no history to protect, so it
    /// does not wait.
    var startedAt: Double?

    /// How many seconds of drift store time may still absorb in this run: it fills at a minute an hour of the
    /// monotonic clock, from nothing at the start, and holds at most a minute.
    var absorbable: Double = 0
}

/// Keeps a wrong wall clock from erasing or scrambling history (condition 1 of the M1-09 review; store.md §7).
///
/// The store keeps its own time. Each run of the app starts afresh: the store cannot tell a restart of the Mac from a
/// relaunch of the app, and does not try.
///
/// - At a start, store time takes the wall clock if it is at or past the last store time. If it is behind, store time
///   takes it only where the caller found no stored history just after it (`wallIsClear`); otherwise store time
///   carries on from its last value. But a last value so late that nothing can go on from it, which no clock gives,
///   holds nothing back (`StoreProgress.lastGoneOnFrom`).
/// - For fifteen minutes after a start, a change of the wall clock of any size is followed as a correction, under the
///   same rule when it moves store time back, and the store writes no reading. What it has written of the connections
///   moves with store time, so a correction is not followed where an earlier start's would move too (`isHeld`).
/// - For the rest of the run, store time advances with the monotonic clock. It absorbs the wall clock's drift within
///   a minute, never below its last value and at most a minute for each hour of the run; a larger jump is not followed.
enum ClockGuard {
    /// How far the two clocks may differ before it counts as a jump, and the most drift absorbed in an hour.
    static let tolerance: Double = 60

    /// How long after a start a jump of the wall clock is still followed, as a correction of a wrong start.
    static let followWindow: Double = 15 * 60

    /// How far store time may leave its monotonic course, or the skew change, at one pull before the pull counts as a
    /// jump: points read before and after it may not line up.
    static let jumpThreshold: Double = 2

    /// The result of one step.
    struct Step: Sendable, Equatable {
        var state: ClockState
        /// Store time now, in Unix seconds.
        var storeTime: Double
        /// Whether store time left its monotonic course, or the skew changed, by more than `jumpThreshold` since the
        /// last pull, or the run started: points read before and after it may not line up.
        var jumped: Bool
        /// Whether the skew changed by more than `jumpThreshold` within the run: the sampler's points stamped before
        /// the change carry the old relation between the wall clock and store time.
        var skewChanged = false
        /// Whether store time may still follow a correction after a start, so nothing may be written yet.
        var settling = false
    }

    /// The wall-clock time store time would move back to at this pull, if the history after it is clear; `nil` when
    /// the step cannot move store time back, so nothing needs checking.
    static func backwardCandidate(_ state: ClockState, now: ClockReading) -> Double? {
        let wall = now.wall.timeIntervalSince1970
        guard let anchor = state.anchor else {
            return state.lastStoreTime.flatMap { wall < $0 ? wall : nil }
        }
        guard let started = state.startedAt, now.monotonic - started <= followWindow else { return nil }
        return wall < now.monotonic + anchor ? wall : nil
    }

    /// Takes the clocks at a pull. `wallIsClear` says whether the store holds no history just after the wall-clock
    /// time, for a step that would move store time back to it (`backwardCandidate`). `isHeld` says whether an earlier
    /// run holds back what a correction forward would move.
    static func step(
        _ state: ClockState,
        now: ClockReading,
        wallIsClear: Bool = false,
        isHeld: Bool = false
    ) -> Step {
        var state = state
        let wall = now.wall.timeIntervalSince1970
        let monotonic = now.monotonic
        let time: Double
        let jumped: Bool
        var skewChanged = false
        if let anchor = state.anchor {
            let kept = monotonic + anchor
            let mayFollow = wall >= kept ? !isHeld : wallIsClear
            time = continued(&state, kept: kept, wall: wall, monotonic: monotonic, mayFollow: mayFollow)
            skewChanged = abs((wall - time) - state.skew) > jumpThreshold
            jumped = abs(time - kept) > jumpThreshold || skewChanged
        } else {
            let last = state.lastStoreTime.flatMap { $0 <= StoreProgress.lastGoneOnFrom ? $0 : nil } ?? wall
            time = wall >= last || wallIsClear ? wall : last
            state.startedAt = state.lastStoreTime == nil ? nil : monotonic
            state.absorbable = 0
            jumped = state.lastStoreTime != nil
        }
        state.anchor = time - monotonic
        state.lastMonotonic = monotonic
        state.lastStoreTime = time
        state.skew = wall - time
        let settling = state.startedAt.map { monotonic - $0 < followWindow } ?? false
        return Step(state: state, storeTime: time, jumped: jumped, skewChanged: skewChanged, settling: settling)
    }

    /// Store time within a run: in the first quarter hour, the wall clock, unless that would move store time back onto
    /// history, or history with it; after it, the monotonic clock, absorbing drift within its limits.
    private static func continued(
        _ state: inout ClockState,
        kept: Double,
        wall: Double,
        monotonic: Double,
        mayFollow: Bool
    ) -> Double {
        let elapsed = max(0, monotonic - (state.lastMonotonic ?? monotonic))
        state.absorbable = min(tolerance, state.absorbable + elapsed * tolerance / 3600)
        if let started = state.startedAt, monotonic - started <= followWindow {
            return mayFollow ? wall : kept
        }
        let last = state.lastStoreTime ?? kept
        let difference = wall - kept
        if abs(difference) <= tolerance {
            let absorbed = min(max(difference, -state.absorbable), state.absorbable)
            let time = max(kept + absorbed, last)
            state.absorbable = max(0, state.absorbable - abs(time - kept))
            return time
        }
        return kept
    }
}
