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
    /// A look later than this leaves more than a quarter of an interval more than the stated interval since the look
    /// before it, and the connections the stated interval would have caught there may have been missed.
    public static func wakeTolerance(for interval: Duration) -> Duration {
        interval / 4
    }

    /// Why a look that begins at `began` for its slot at `slot` is late, or no cause when it is on time.
    ///
    /// Late because the look before it overran when that look ended after the slot plus the tolerance; late because
    /// the provider did not get to run otherwise. A provider's first look (no look before it) is never late.
    public static func lateness(
        slot: Duration,
        began: Duration,
        previousEnded: Duration?,
        tolerance: Duration
    ) -> SpanCauses {
        guard let previousEnded, began > slot + tolerance else { return [] }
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
    public static func gap(lastCompletedLook: Date?, look: Date, causes: SpanCauses) -> ObservationGap? {
        guard let lastCompletedLook, look > lastCompletedLook, let reason = reason(for: causes) else { return nil }
        return ObservationGap(from: lastCompletedLook, to: look, reason: reason)
    }
}
