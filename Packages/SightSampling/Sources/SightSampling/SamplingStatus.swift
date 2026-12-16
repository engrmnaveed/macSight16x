// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the sampling provider is doing now, and what it has counted: stream moments, durations and counts only, never
/// a name, a path or an argument (architecture §16.9).
///
/// A stream says nothing between two looks, and nothing while a look is under way: a gap is sent only once observing
/// has resumed (§16.2). So a silent stream alone cannot tell a quiet Mac from a provider stuck inside a system call.
/// This value can: a reader takes it at any time, and the provider answers it while a look's reads are under way, since
/// they run off its actor. A reader shows the provider as stuck when `overdueSince` is set (`lookUnderWaySince` and
/// `roundUnderWaySince` say where), as not observing when `latestLookFailed` is, and only otherwise a silent stream as
/// quiet.
public struct SamplingStatus: Sendable, Equatable {
    /// The stream moment this status describes: the provider's clock when it was taken, as its events are stamped.
    public var moment: Date

    /// Whether the provider is turned on.
    public var isOn: Bool

    /// The interval of its looks now: five seconds in the background, one while either seam is watched.
    public var interval: Duration

    /// When the look under way began, the moment that will stamp its events, or `nil` when no look is under way.
    public var lookUnderWaySince: Date?

    /// When the round of the fork watch under way began, or `nil` when none is: a look that comes due waits for it.
    public var roundUnderWaySince: Date?

    /// From when the provider is overdue, or `nil` while it keeps its schedule: past this moment the look under way has
    /// not ended, or the next has not begun, within its interval and tolerance, and the look that follows will send a
    /// gap over the span. Until then the stream is silent because the provider is stuck or behind, never because
    /// nothing happened.
    public var overdueSince: Date?

    /// The moment of the latest look that completed, or `nil` before the first.
    public var latestCompletedLook: Date?

    /// Whether the latest look did not complete, its process list unread: the span since the last completed look is
    /// lost, and the next look that completes sends the gap over it.
    public var latestLookFailed: Bool

    /// How many looks have completed since the provider started.
    public var looksCompleted: Int

    /// The person's processes the latest completed look could not use (refused, owner unread, or out of scope while
    /// holding reported connections); `notReported` before the first. The interface says "Could not be read" with it.
    public var unreadableProcesses: Observed<UInt32>

    /// Listed processes whose key the latest completed look could not read, so it could not report them;
    /// `notReported` before the first.
    public var unidentifiedProcesses: Observed<UInt32>

    /// Socket records the latest completed look read that did not check out and were passed over, the rest of their
    /// processes read as usual; `notReported` before the first.
    public var socketsPassedOver: Observed<UInt32>

    /// Exited processes the provider's table let go at its limit, before their time, since the provider started.
    public var exitsDropped: UInt64

    /// What the fork watch has done since the provider started, counts and durations only.
    public var forkWatch: ForkWatchCounts

    /// How many processes the fork watch watches now.
    public var processesWatched: Int

    /// How many children the fork watch polls now.
    public var childrenPolled: Int

    /// Since when notices have waited with the fork watch for want of budget, or `nil` while none do: while set, the
    /// watch is saturated, and a child that starts and ends meanwhile is in no count.
    public var noticesHeldBackSince: Date?
}

public extension SamplingStatus {
    /// Whether the provider is overdue: stuck in a look or a round, or not woken in time.
    var isOverdue: Bool {
        overdueSince != nil
    }
}

public extension SamplingCore {
    /// What the provider is doing at `elapsed`, the time just read from its clock, and what it has counted. Pure: it
    /// reads what the core holds and nothing else.
    func status(at elapsed: Duration, isOn: Bool, looksCompleted: Int) -> SamplingStatus {
        let counts = state.latestCounts
        let overdue = isOn ? scheduler.overdueAfter().flatMap { elapsed > $0 ? $0 : nil } : nil
        return SamplingStatus(
            moment: time.moment(afterElapsed: elapsed),
            isOn: isOn,
            interval: scheduler.intervalInForce,
            lookUnderWaySince: scheduler.lookBegan.map(time.moment(afterElapsed:)),
            roundUnderWaySince: watchRoundBegan.map(time.moment(afterElapsed:)),
            overdueSince: overdue.map(time.moment(afterElapsed:)),
            latestCompletedLook: state.lastCompletedLook,
            latestLookFailed: roundsWaitForLook,
            looksCompleted: looksCompleted,
            unreadableProcesses: counts.map { .known($0.unreadableProcesses) } ?? .unknown(.notReported),
            unidentifiedProcesses: counts.map { .known($0.unidentifiedProcesses) } ?? .unknown(.notReported),
            socketsPassedOver: latestLook.map { .known(UInt32(clamping: $0.socketsUnclassified)) }
                ?? .unknown(.notReported),
            exitsDropped: UInt64(clamping: state.table.exitsDroppedAtLimit),
            forkWatch: forkWatch.counts,
            processesWatched: forkWatch.watched.count,
            childrenPolled: forkWatch.polled.count,
            noticesHeldBackSince: noticesHeldBackSince.map(time.moment(afterElapsed:))
        )
    }
}
