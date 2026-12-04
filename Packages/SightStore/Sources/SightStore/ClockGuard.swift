// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the store keeps about its two clocks, between pulls and between launches.
struct ClockState: Sendable, Equatable {
    /// A wall-clock time seen while running, and how long the store had run by then.
    struct Checkpoint: Sendable, Equatable {
        /// Seconds the store had run, summed over launches.
        let running: Double
        /// The wall clock then, in Unix seconds.
        let wall: Double
    }

    /// Wall clock minus monotonic clock at the last pull. It stays put unless the wall clock is set or the Mac
    /// restarts.
    var offset: Double?

    /// The monotonic second from which the two clocks have agreed without a break.
    var agreeSince: Double?

    /// Seconds the store has run, summed over launches. Time the app was not running does not count.
    var runningTotal: Double = 0

    /// The wall-clock time that retention and downsampling measure from, in Unix seconds. It never goes back, and it
    /// only moves to a time the clocks have vouched for.
    var reference: Double?

    /// Times seen while running, oldest first: one at each launch and one an hour while running.
    var checkpoints: [Checkpoint] = []
}

/// Keeps a wrong wall clock from erasing history (condition 1 of the M1-09 review, docs/engineering/store.md §7).
///
/// Retention and downsampling measure age from `ClockState.reference`, never from the wall clock directly. The
/// reference follows the wall clock only once the wall clock has been vouched for, in one of two ways:
/// - the wall and monotonic clocks have agreed for a day without a break, in this boot; or
/// - a wall-clock time was seen, and the store has since run for a day (summed over launches) without the wall clock
///   going back past it.
///
/// A jump in either direction resets the first. A jump back also drops the times seen after the new time, so a
/// wrong time set forward and corrected within a day is never vouched for. A restart of the Mac resets the first too,
/// because the monotonic clock starts again; the second carries on.
enum ClockGuard {
    /// How far the two clocks may drift apart between pulls before it counts as a jump.
    static let tolerance: Double = 60

    /// How long a time has to stand before retention trusts it.
    static let trustAfter: Double = 86400

    /// How often a time is put aside while running.
    static let checkpointEvery: Double = 3600

    /// The result of one step.
    struct Step: Sendable, Equatable {
        var state: ClockState
        /// Whether the wall clock went back past what was already written.
        var movedBack: Bool
        /// Whether the checkpoints changed and need writing.
        var checkpointsChanged: Bool
    }

    /// Takes the clocks at a pull. `previous` is the last pull of this launch, or `nil` for the first;
    /// `pulledThrough` is the end of the newest minute written, by any launch.
    static func step(
        _ state: ClockState,
        now: ClockReading,
        previous: ClockReading?,
        pulledThrough: Int64?
    ) -> Step {
        var state = state
        let wall = now.wall.timeIntervalSince1970
        let offset = wall - now.monotonic
        state.runningTotal += previous.map { max(0, now.monotonic - $0.monotonic) } ?? 0
        if !(state.offset.map { abs(offset - $0) <= tolerance } ?? false) {
            state.agreeSince = now.monotonic
        }
        state.offset = offset

        var changed = false
        let movedBack = pulledThrough.map { wall + tolerance < Double($0) } ?? false
        if movedBack {
            state.checkpoints.removeAll { $0.wall > wall }
            changed = true
        }
        if previous == nil || state.checkpoints.last
            .map({ state.runningTotal - $0.running >= checkpointEvery }) ?? true
        {
            state.checkpoints.removeAll { $0.running == state.runningTotal }
            state.checkpoints.append(ClockState.Checkpoint(running: state.runningTotal, wall: wall))
            changed = true
        }

        var vouched: [Double] = []
        if let since = state.agreeSince, now.monotonic - since >= trustAfter {
            vouched.append(wall)
        }
        if let index = state.checkpoints.lastIndex(where: { state.runningTotal - $0.running >= trustAfter }) {
            vouched.append(state.checkpoints[index].wall)
            if index > 0 {
                state.checkpoints.removeFirst(index)
                changed = true
            }
        }
        if let newest = vouched.max() {
            state.reference = max(state.reference ?? newest, newest)
        }
        return Step(state: state, movedBack: movedBack, checkpointsChanged: changed)
    }
}
