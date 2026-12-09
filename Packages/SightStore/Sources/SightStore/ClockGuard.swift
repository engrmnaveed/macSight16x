// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the store keeps about time, between pulls and between launches.
struct ClockState: Sendable, Equatable {
    /// Store time minus the monotonic clock. Within one boot, store time is the monotonic clock plus this.
    var anchor: Double?

    /// The monotonic clock at the last pull. It only counts forward within a boot, so a smaller value means the Mac
    /// restarted.
    var lastMonotonic: Double?

    /// Store time at the last pull, in Unix seconds.
    var lastStoreTime: Double?

    /// The monotonic clock when store time was last taken at a restart, or `nil` before the first restart: the first
    /// launch has no history to protect.
    var bootStarted: Double?

    /// Wall clock minus store time at the last pull. Zero unless the wall clock jumped and store time did not follow.
    var skew: Double = 0
}

/// Keeps a wrong wall clock from erasing or scrambling history (condition 1 of the M1-09 review; store.md §7).
///
/// The store keeps its own time. Within a boot it advances only with the monotonic clock, which keeps counting
/// while the Mac sleeps and cannot be set. The wall clock is followed only where it agrees with store time to within
/// a minute, so ordinary drift is absorbed and a jump of any size, in either direction and however long it lasts,
/// moves nothing.
///
/// After a restart the monotonic clock starts again, and the wall clock is the only source left. Store time takes it
/// if it is at or past the last store time. If it is behind, store time takes it only where that puts store time on
/// no history the store holds (the caller checks, and passes `wallIsClear`); otherwise store time carries on from
/// where it was, for that boot. For fifteen minutes after a restart a correction of the wall clock is followed under
/// the same rule, which is when a network time correction usually comes; during them the store writes nothing.
enum ClockGuard {
    /// How far the two clocks may differ before it counts as a jump.
    static let tolerance: Double = 60

    /// How long after a restart a jump of the wall clock is still followed, as a correction of a wrong start.
    static let followWindow: Double = 15 * 60

    /// The result of one step.
    struct Step: Sendable, Equatable {
        var state: ClockState
        /// Store time now, in Unix seconds.
        var storeTime: Double
        /// Whether the relation between the wall clock and store time changed since the last pull, or the Mac
        /// restarted: points read before and after it may not line up, so nothing is read again across it.
        var jumped: Bool
        /// Whether store time may still follow a correction after a restart, so nothing may be written yet.
        var settling = false
    }

    /// The wall-clock time store time would move back to at this pull, if the history after it is clear; `nil` when
    /// the step moves store time back to no earlier time, so nothing needs checking.
    static func backwardCandidate(_ state: ClockState, now: ClockReading) -> Double? {
        let wall = now.wall.timeIntervalSince1970
        let monotonic = now.monotonic
        if let anchor = state.anchor, let last = state.lastMonotonic, monotonic + 1 >= last {
            let kept = monotonic + anchor
            guard let started = state.bootStarted, monotonic - started <= followWindow else { return nil }
            return wall < kept - tolerance ? wall : nil
        }
        guard let lastTime = state.lastStoreTime else { return nil }
        return wall < lastTime ? wall : nil
    }

    /// Takes the clocks at a pull. `wallIsClear` says whether the store holds no history just after the wall-clock
    /// time, for a step that would move store time back to it (`backwardCandidate`).
    static func step(_ state: ClockState, now: ClockReading, wallIsClear: Bool = false) -> Step {
        var state = state
        let wall = now.wall.timeIntervalSince1970
        let monotonic = now.monotonic
        let time: Double
        var jumped: Bool
        if let anchor = state.anchor, let last = state.lastMonotonic, monotonic + 1 >= last {
            let kept = monotonic + anchor
            if abs(wall - kept) <= tolerance {
                time = wall
            } else if let started = state.bootStarted, monotonic - started <= followWindow {
                time = wall >= kept || wallIsClear ? wall : kept
            } else {
                time = kept
            }
            jumped = abs((wall - time) - state.skew) > tolerance
        } else {
            // The first launch, or the Mac restarted: the wall clock is all there is.
            let lastTime = state.lastStoreTime ?? wall
            time = wall >= lastTime || wallIsClear ? wall : lastTime
            state.bootStarted = state.anchor == nil ? nil : monotonic
            jumped = state.anchor != nil
        }
        state.anchor = time - monotonic
        state.lastMonotonic = monotonic
        state.lastStoreTime = time
        state.skew = wall - time
        let settling = state.bootStarted.map { monotonic - $0 < followWindow } ?? false
        return Step(state: state, storeTime: time, jumped: jumped, settling: settling)
    }
}
