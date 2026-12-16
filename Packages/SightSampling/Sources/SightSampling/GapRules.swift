// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The sampling provider's rules for its own gaps, as pure functions (architecture §16.2, §16.5).
///
/// A span the provider itself lost runs from the time of its last completed look to the time of the look that
/// follows the loss, and is sent at that look, once observing has resumed. A look that hit a cap but sent its events
/// counts as completed. No resync follows such a gap: the stream simply continues.
public enum GapRules {
    /// How late after its slot a look may begin and still count as on time: a quarter of the interval.
    ///
    /// Timer coalescing and scheduling delay a wakeup a little; the provider's timer asks for less leeway than this.
    /// A look later than this after its slot, and more than the interval and this after the look before it, has left
    /// a span longer than the stream promises, and the connections the stated interval would have caught there may
    /// have been missed.
    public static func wakeTolerance(for interval: Duration) -> Duration {
        interval / 4
    }

    /// Why a look that begins at `began` for its slot at `slot`, on the grid of `interval`, is late, or no cause when
    /// it is on time.
    ///
    /// A look is late only if both hold: it began more than the tolerance after its slot, and more than the interval
    /// plus the tolerance after `previousBegan`, when the look before it began (or, for the first look after the
    /// provider was turned on, when it was turned on). So no gap for lateness covers a span no longer than the interval
    /// plus the tolerance; a gap for a cap, for being turned off or for a failed source may. Late because the work
    /// before it overran when that work ended after the slot plus the tolerance: the look before it, or a round of the
    /// fork watch that the look waited for (`previousEnded` is then the later of the two ends); late because the
    /// provider did not get to run otherwise. A provider's first look (no look before it) is never late.
    public static func lateness(
        slot: Duration,
        interval: Duration,
        began: Duration,
        previousBegan: Duration?,
        previousEnded: Duration?
    ) -> SpanCauses {
        let tolerance = wakeTolerance(for: interval)
        guard let previousBegan, let previousEnded, began > slot + tolerance,
              began > previousBegan + interval + tolerance
        else { return [] }
        return previousEnded > slot + tolerance ? .overran : .wokeLate
    }

    /// The reason a lost span is reported with, from what went wrong in it, or `nil` when nothing did.
    ///
    /// One span gets one reason, the first that applies: the person turned it off; the source failed; the provider
    /// fell behind (a look overran or hit a cap); it was not running (it woke late). The earlier reasons say more
    /// about the provider than about the Mac's schedule, and must not be hidden behind a later one.
    public static func reason(for causes: SpanCauses) -> GapReason? {
        if causes.contains(.switchedOff) {
            return .switchedOff
        }
        if causes.contains(.sourceFailed) {
            return .sourceFailed
        }
        if !causes.isDisjoint(with: [.overran, .hitCap]) {
            return .fellBehind
        }
        if causes.contains(.wokeLate) {
            return .notRunning
        }
        return nil
    }

    /// The provider's own gap, sent at the look at `look`: from its last completed look to this one, for what went
    /// wrong in between. `nil` when nothing did, when there was no completed look before (nothing came before the
    /// stream to be missed), or when the span has no length.
    ///
    /// The gap starts no earlier than `notBefore`, the moment of the latest round of the fork watch: that round sent
    /// events after the last look, and a gap that started before them would take the stream's time back (§16.2). After
    /// a look that failed the core runs no round until a look completes, so that round came before the failure.
    public static func gap(
        lastCompletedLook: Date?,
        notBefore latestRound: Date? = nil,
        look: Date,
        causes: SpanCauses
    ) -> ObservationGap? {
        guard let lastCompletedLook, let reason = reason(for: causes) else { return nil }
        let from = latestRound.map { max($0, lastCompletedLook) } ?? lastCompletedLook
        guard look > from else { return nil }
        return ObservationGap(from: from, to: look, reason: reason)
    }
}
