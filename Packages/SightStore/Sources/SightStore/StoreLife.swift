// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One run of the app by the store's clock: when it began, how far store time was corrected since, and by how much what
/// the pipeline wrote in it was moved for that (store.md §7).
///
/// The pipeline goes by a time that no correction moves: store time as it was at the start, carried on by the monotonic
/// clock. What it hands the store is moved by `moved` as it is written, and what is already stored is moved when
/// `moved` changes, so the two always agree.
struct StoreLife: Sendable, Equatable {
    /// How long after a start the clock has had time to be put right. From then on what it says is believed over a run
    /// of an earlier start that never settled (`StoreTimeCorrection`).
    static let clockStands: Double = 10 * 60

    /// When it began, in the pipeline's time: at the first step of the clocks, or before it, when the app started
    /// (`reachBack`).
    private(set) var began: Double

    /// When the first step of the clocks was taken, by the monotonic clock.
    private let start: Double

    /// Store time less the monotonic clock.
    private var anchor: Double

    /// By how many seconds store time was corrected since the start.
    private var corrected: Double = 0

    /// By how many seconds what the pipeline gives is moved: a whole number, so that every sum is exact, and two times
    /// that were equal still are. It follows `corrected` once that is more than two seconds away.
    private(set) var moved: Double = 0

    /// The last provider run that was stored before this start, or a lower number once an erase has taken it away
    /// (`StoreTimeKeeper.opened(_:in:)`). The runs of this start come after it, and nothing holds them while their time
    /// may still be corrected.
    var runsBefore: Int64 = 0

    /// What gave way to this start and does not stand where it was written, the earliest first (`StoreTimeCorrection`).
    var gaveWay: [StoreTimeStretch] = []

    /// Whether a step of the clocks said that store time follows no more corrections.
    private(set) var isSettled: Bool

    /// Begins with the clocks as the first step left them. `nil` where no step was taken.
    init?(_ state: ClockState) {
        guard let anchor = state.anchor, let monotonic = state.lastMonotonic else { return nil }
        self.anchor = anchor
        // As `pipelineTime(at:)` says it, so that no time given later is before it.
        began = monotonic + anchor
        start = monotonic
        isSettled = state.isSettled
    }

    /// Begins at an earlier moment of the pipeline's time, from which on nothing was stored before this start.
    mutating func reachBack(to moment: Double) {
        began = min(began, moment)
    }

    /// Whether the clock has had time to be put right, at a moment of the monotonic clock.
    func hasStood(at monotonic: Double) -> Bool {
        monotonic - start >= Self.clockStands
    }

    /// Whether nothing that is stored can move any more, at a moment of the monotonic clock. Where no step said so,
    /// because none could be saved, one that was taken while something still could is over after twice that time.
    func isSettled(at monotonic: Double) -> Bool {
        isSettled || monotonic - start >= 2 * ClockGuard.followWindow
    }

    /// When it began, in the time what is stored has now.
    var storedStart: Double {
        began + moved
    }

    /// What was written since it began, as it is stored, until some seconds after a moment of the monotonic clock.
    func written(until monotonic: Double, and margin: Double = 0) -> StoreTimeStretch {
        StoreTimeStretch(from: storedStart, through: pipelineTime(at: monotonic) + moved + margin, moved: moved)
    }

    /// Store time at a moment of the monotonic clock.
    func storeTime(at monotonic: Double) -> Double {
        monotonic + anchor
    }

    /// The time the pipeline goes by, which no correction moves.
    func pipelineTime(at monotonic: Double) -> Double {
        monotonic + anchor - corrected
    }

    /// By how many whole seconds what is stored would move if store time became a wall-clock time now.
    func seconds(to wall: Double, at monotonic: Double) -> Double {
        Self.whole(corrected + wall - storeTime(at: monotonic) - moved)
    }

    /// Takes in a step of the clocks, and returns by how many whole seconds what is stored is to move with it.
    mutating func follow(_ state: ClockState) -> Double {
        guard let next = state.anchor else { return 0 }
        if state.followsCorrections {
            corrected += next - anchor
        }
        anchor = next
        isSettled = state.isSettled
        let seconds = Self.whole(corrected - moved)
        moved += seconds
        return seconds
    }

    /// Two seconds or less are no correction, as for the readings (`ClockGuard.jumpThreshold`).
    private static func whole(_ seconds: Double) -> Double {
        abs(seconds) > ClockGuard.jumpThreshold ? seconds.rounded() : 0
    }

    // MARK: - Between the pipeline and the store

    /// A time of the pipeline's as it is stored. One from before the start is an earlier run's, which the store gave
    /// it, and stays.
    func stored(_ time: Date) -> Date {
        time.stored >= began ? time.addingTimeInterval(moved) : time
    }

    /// A stored time as the pipeline is given it, so that it comes back as it was.
    func given(_ time: Date) -> Date {
        time.stored >= storedStart ? time.addingTimeInterval(-moved) : time
    }

    /// The whole minutes that minutes of coverage move by.
    var movedMinutes: Int64 {
        Self.minutes(in: moved)
    }

    /// The whole number of minutes nearest to some seconds.
    static func minutes(in seconds: Double) -> Int64 {
        Int64((seconds / 60).rounded())
    }
}

extension ClockState {
    /// How long after the start the last step was, or `nil` on the first run ever, which follows no correction.
    private var sinceStart: Double? {
        startedAt.flatMap { started in lastMonotonic.map { $0 - started } }
    }

    /// Whether the last step still followed any change of the wall clock as a correction.
    var followsCorrections: Bool {
        sinceStart.map { $0 <= ClockGuard.followWindow } ?? false
    }

    /// Whether no later step does.
    var isSettled: Bool {
        sinceStart.map { $0 >= ClockGuard.followWindow } ?? true
    }
}
