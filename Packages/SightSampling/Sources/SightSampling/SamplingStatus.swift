// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the sampling provider is doing now, and what it has counted: stream moments, durations and counts only, never
/// a name, a path or an argument (architecture §16.9).
///
/// A stream says nothing between two looks, and nothing while a look is under way: a gap is sent only once observing
/// has resumed (§16.2). So a silent stream alone cannot tell a quiet Mac from a provider stuck inside a system call.
/// This value can: a reader takes it at any time, and the provider answers it while a look's reads are under way, since
/// they run off its actor. Overdue is the lateness rule's own time (`LookScheduler.overdueAfter()`): past it the look
/// under way has not ended, or the next has not begun, within its interval and tolerance, so the look that follows
/// sends a gap over the span. A reader shows, in this order (connections/sampling.md §5):
/// - off, when `isOn` is false;
/// - stuck, when `overdueSince` is set and a look or a round is under way (`lookUnderWaySince`, `roundUnderWaySince`);
/// - behind, when `overdueSince` is set and neither is: the look before overran and the next waits for its slot, or the
///   provider was not woken in time; and while the look that began late is itself under way (`lookUnderWayIsLate`),
///   until it completes and sends the gap;
/// - not observing, when `latestLookFailed` is set;
/// - behind a cap, when `signingPaused` or `latestLookHitCap` is, or less than a minute after one of the two limits
///   (`lookLimited`, `watchLimited`);
/// - starting, when `turnedOnSince` is set: no look begun since the provider was turned on has completed;
/// - and only otherwise a silent stream as quiet.
/// Looks go on during a pause in signing. The pause sends no gap and changes neither of the spans kept for the
/// day (`lookLimited` and `watchLimited`).
public struct SamplingStatus: Sendable, Equatable {
    /// The stream moment this status describes: the provider's clock when it was taken, as its events are stamped.
    public var moment: Date

    /// Whether the provider is turned on.
    public var isOn: Bool

    /// The interval of its looks now: five seconds in the background, one while either seam is watched.
    public var interval: Duration

    /// When the look under way began, the moment that will stamp its events; `nil` when no look is under way.
    public var lookUnderWaySince: Date?

    /// Whether the look under way began late: the span before it is lost, and the gap for it (`fellBehind` or
    /// `notRunning`) comes when that look completes. The provider is behind until then.
    public var lookUnderWayIsLate: Bool

    /// When the fork watch's round under way began, a look that comes due waiting for it; `nil` when none is.
    public var roundUnderWaySince: Date?

    /// From when the provider is overdue, so stuck or behind and never quiet; `nil` while it keeps its schedule.
    public var overdueSince: Date?

    /// The moment of the latest look that completed, or `nil` before the first.
    public var latestCompletedLook: Date?

    /// Whether the latest look failed to read the process list: the span since the last completed look is lost.
    public var latestLookFailed: Bool

    /// Whether the latest completed look stopped at a cap. Where its list of processes did, the next look sends a gap
    /// (`fellBehind`) over the span; where its sockets did, `lookLimited` says when.
    public var latestLookHitCap: Bool

    /// No more signatures can be read until a check left behind returns. Looks continue without a gap.
    public var signingPaused = false

    /// When the provider was turned on, while no look begun since then has completed; `nil` once one has.
    public var turnedOnSince: Date?

    /// How many looks have completed since the provider started.
    public var looksCompleted: Int

    /// The person's processes the latest completed look could not use ("Could not be read"); `notReported` before it.
    public var unreadableProcesses: Observed<UInt32>

    /// Listed processes whose key the latest completed look could not read, so unreported; `notReported` before it.
    public var unidentifiedProcesses: Observed<UInt32>

    /// Socket records the latest completed look passed over, as not checking out; `notReported` before the first look.
    public var socketsPassedOver: Observed<UInt32>

    /// Exited processes the provider's table let go at its limit, before their time, since the provider started.
    public var exitsDropped: UInt64

    /// What the fork watch has done since the provider started, counts and durations only.
    public var forkWatch: ForkWatchCounts

    /// How many processes the fork watch watches now.
    public var processesWatched: Int

    /// How many children the fork watch polls now.
    public var childrenPolled: Int

    /// Since when notices have waited with the fork watch for want of budget, so it is saturated; `nil` while none do,
    /// which does not say that it keeps up: its polls are held back long before its notices are.
    public var noticesHeldBackSince: Date?

    /// The latest span in which the fork watch was at its limit (`LimitSpan`), in stream time and with the reason
    /// `watchLimited`; `nil` when it never was. It grows under the same start while the watch stays there. A
    /// short-lived program may have been missed in it, and its connections with it.
    public var watchLimited: ObservationGap?

    /// The latest span in which looks stopped at the most sockets one reads (`LookLimit`), in stream time and with the
    /// reason `lookLimited`; `nil` when none ever did. It grows as `watchLimited` does. Some programs went unread in
    /// it, which nothing names, and a connection of theirs that opened and closed meanwhile may have been missed.
    public var lookLimited: ObservationGap?
}

public extension SamplingStatus {
    /// What a reader shows: the first state of connections/sampling.md §5's table that holds.
    enum Reading: String, Sendable, Hashable, CaseIterable {
        /// The provider is turned off.
        case off
        /// Overdue with a look or a round under way: stuck in its reads.
        case stuck
        /// Overdue with nothing under way, or a look under way that began late: the span before it is lost.
        case behind
        /// The latest look could not read the process list.
        case notObserving
        /// Signatures are paused, the latest look stopped at a cap, or a look or watch limit was reached recently.
        case behindCap
        /// Turned on, and no look begun since has completed.
        case starting
        /// None of the above: no look has been lost.
        case quiet
    }

    /// What a reader shows, the first state that holds: a late look under way reads behind, never on schedule.
    var reading: Reading {
        let underWay = lookUnderWaySince != nil || roundUnderWaySince != nil
        return if !isOn {
            .off
        } else if isOverdue, underWay {
            .stuck
        } else if isOverdue || lookUnderWayIsLate {
            .behind
        } else if latestLookFailed {
            .notObserving
        } else if signingPaused || latestLookHitCap || isLimited {
            .behindCap
        } else if turnedOnSince != nil {
            .starting
        } else {
            .quiet
        }
    }

    /// Whether the provider is past the time its schedule allows: stuck in a look or a round, or the next look not
    /// begun in time. A late look under way is behind without being overdue: `reading` says so.
    var isOverdue: Bool {
        overdueSince != nil
    }

    /// Whether the provider is at one of its two limits, or was less than a minute ago: a sign that comes within that
    /// time goes on with the same span (`LimitSpan.joinedWithin`).
    var isLimited: Bool {
        [watchLimited, lookLimited].compactMap(\.self)
            .contains { moment.timeIntervalSince($0.to) < LimitSpan.joinedWithin / .seconds(1) }
    }
}

extension SamplingCore {
    /// When the provider was last turned on, if no look begun since then has completed.
    var turnedOnWithNoLookSince: Duration? {
        guard let turnedOn = scheduler.turnedOnAt else { return nil }
        if let look = lastCompletedLookElapsed, look >= turnedOn {
            return nil
        }
        return turnedOn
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
            lookUnderWayIsLate: scheduler.lookUnderWayIsLate,
            roundUnderWaySince: watchRoundBegan.map(time.moment(afterElapsed:)),
            overdueSince: overdue.map(time.moment(afterElapsed:)),
            latestCompletedLook: state.lastCompletedLook,
            latestLookFailed: roundsWaitForLook,
            latestLookHitCap: counts.map { $0.processListHitCap || $0.socketsHitCap } ?? false,
            turnedOnSince: isOn ? turnedOnWithNoLookSince.map(time.moment(afterElapsed:)) : nil,
            looksCompleted: looksCompleted,
            unreadableProcesses: counts.map { .known($0.unreadableProcesses) } ?? .unknown(.notReported),
            unidentifiedProcesses: counts.map { .known($0.unidentifiedProcesses) } ?? .unknown(.notReported),
            socketsPassedOver: latestLook.map { .known(UInt32(clamping: $0.socketsUnclassified)) }
                ?? .unknown(.notReported),
            exitsDropped: UInt64(clamping: state.table.exitsDroppedAtLimit),
            forkWatch: forkWatch.counts,
            processesWatched: forkWatch.watched.count,
            childrenPolled: forkWatch.polled.count,
            noticesHeldBackSince: noticesHeldBackSince.map(time.moment(afterElapsed:)),
            watchLimited: gap(over: forkWatch.limited, .watchLimited),
            lookLimited: gap(over: lookLimit.span, .lookLimited)
        )
    }

    /// A span at one of the limits in stream time, with the reason that says which.
    private func gap(over span: LimitSpan?, _ reason: GapReason) -> ObservationGap? {
        span.flatMap { span in
            ObservationGap(
                from: time.moment(afterElapsed: span.from), to: time.moment(afterElapsed: span.to), reason: reason
            )
        }
    }
}
