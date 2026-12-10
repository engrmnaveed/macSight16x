// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides when the sampling provider looks, and what each look must say about the time before it.
///
/// A pure value: the provider tells it the time on its continuous clock, measured from its start, and it never reads
/// a clock. Looks fall on a grid of slots, whole multiples of the interval from the start: every five seconds, or
/// every second while either seam is watched. A change of attention takes effect from the next look, never in the
/// middle of one, and so does the interval: the next look is the first slot of the new interval after the last
/// look's slot and not before the change, so from five seconds to one it comes within a second. A change never erases
/// lateness: one that comes after the slot that was due before it, and that slot's tolerance, have passed notes then
/// why that slot was lost, and the next look reports it. The scheduler never
/// looks several times to catch up: a look that overran, or a wakeup that came late, moves the next look to the
/// grid's next slot, and the look that follows says why the span before it was lost (`GapRules`).
public struct LookScheduler: Sendable, Equatable {
    /// The interval while nobody is watching.
    public static let backgroundInterval: Duration = .seconds(5)

    /// The interval while someone watches connections or processes (spike S7 §4.5).
    public static let watchedInterval: Duration = .seconds(1)

    /// The interval for an attention.
    public static func interval(for attention: Attention) -> Duration {
        attention.isWatched ? watchedInterval : backgroundInterval
    }

    /// What the connection seam asked for last.
    public private(set) var connectionAttention = Attention.background

    /// What the process seam asked for last.
    public private(set) var processAttention = Attention.background

    /// What the last look began under: the two seams combined, as they stood then.
    public private(set) var attentionInForce = Attention.background

    /// Whether the person has turned the provider off: no look is due until it is turned on again.
    public private(set) var isSwitchedOff = false

    /// The slot of the last look begun.
    private var lastSlot: Duration?
    /// When the last look ended.
    private var lastEnded: Duration?
    private var isLooking = false
    /// The time of a change the next look must not come before: a change of attention, or turning on again.
    private var notBefore: Duration?
    private var wasSwitchedOff = false
    /// Why a slot was lost before a change of attention moved the schedule: reported by the next look.
    private var lostBeforeChange: SpanCauses = []

    /// Makes a scheduler for a provider that has just started: its first look is due at once.
    public init() {}

    /// The two seams' attention combined: watched when either is, with the focus of both.
    public var requestedAttention: Attention {
        connectionAttention.combined(with: processAttention)
    }

    /// The interval the last look began under, which capabilities report.
    public var intervalInForce: Duration {
        Self.interval(for: attentionInForce)
    }

    /// Notes what the connection seam asks for now. It takes effect from the next look; a slot already lost stays
    /// lost.
    public mutating func setConnectionAttention(_ attention: Attention, at now: Duration) {
        noteLateness(at: now)
        connectionAttention = attention
        notBefore = now
    }

    /// Notes what the process seam asks for now. It takes effect from the next look; a slot already lost stays lost.
    public mutating func setProcessAttention(_ attention: Attention, at now: Duration) {
        noteLateness(at: now)
        processAttention = attention
        notBefore = now
    }

    /// When the next look should begin, or `nil` while a look is under way or the provider is turned off.
    ///
    /// The next look's slot. After a look that ended later than that slot: at once if the end is still within the
    /// slot's tolerance, otherwise the first slot after the end.
    public func nextDue() -> Duration? {
        guard !isSwitchedOff, !isLooking else { return nil }
        let slot = scheduledSlot
        guard let lastEnded, lastEnded > slot else { return slot }
        let interval = Self.interval(for: requestedAttention)
        if lastEnded <= slot + GapRules.wakeTolerance(for: interval) {
            return lastEnded
        }
        return Self.slot(of: interval, atOrAfter: lastEnded)
    }

    /// Begins a look at `now`: the attention asked for is put in force, and the look learns what went wrong since the
    /// look before it (a late wakeup, an overrun, being turned off). A look begun while the provider is turned off
    /// turns it on.
    public mutating func beginLook(at now: Duration) -> LookStart {
        let slot = scheduledSlot
        attentionInForce = requestedAttention
        notBefore = nil
        let interval = intervalInForce
        let tolerance = GapRules.wakeTolerance(for: interval)
        var causes: SpanCauses = []
        if lastSlot != nil {
            causes = GapRules.lateness(slot: slot, began: now, previousEnded: lastEnded, tolerance: tolerance)
        }
        causes.formUnion(lostBeforeChange)
        lostBeforeChange = []
        if wasSwitchedOff || isSwitchedOff {
            causes.insert(.switchedOff)
        }
        lastSlot = now <= slot + tolerance ? slot : max(slot, Self.slot(of: interval, atOrBefore: now))
        isLooking = true
        isSwitchedOff = false
        wasSwitchedOff = false
        return LookStart(elapsed: now, attention: attentionInForce, interval: interval, causes: causes)
    }

    /// Notes that the look under way ended at `now`.
    public mutating func endLook(at now: Duration) {
        lastEnded = now
        isLooking = false
    }

    /// Notes that the person turned the provider off. The look after it is turned on again says so.
    public mutating func switchOff() {
        isSwitchedOff = true
        wasSwitchedOff = true
    }

    /// Notes that the person turned the provider on again at `now`: the next look is the first slot from then.
    public mutating func switchOn(at now: Duration) {
        isSwitchedOff = false
        notBefore = now
    }
}

private extension LookScheduler {
    /// Before a change of attention moves the schedule, notes whether the slot due until then was already lost: its
    /// tolerance has passed with no look. Lost because a look was still running, or because the provider did not get
    /// to run. Nothing is noted before the first look or while the provider is turned off.
    mutating func noteLateness(at now: Duration) {
        guard lastSlot != nil, !isSwitchedOff, !wasSwitchedOff else { return }
        let slot = scheduledSlot
        let tolerance = GapRules.wakeTolerance(for: Self.interval(for: requestedAttention))
        guard now > slot + tolerance else { return }
        if isLooking {
            lostBeforeChange.insert(.overran)
        } else {
            lostBeforeChange.formUnion(
                GapRules.lateness(slot: slot, began: now, previousEnded: lastEnded, tolerance: tolerance)
            )
        }
    }

    /// The slot the next look belongs to: the first slot of the interval asked for after the last look's slot, and
    /// not before a change still to take effect. The first look's slot is the start.
    var scheduledSlot: Duration {
        let interval = Self.interval(for: requestedAttention)
        var slot = lastSlot.map { Self.slot(of: interval, after: $0) } ?? .zero
        if let notBefore, slot < notBefore {
            slot = Self.slot(of: interval, atOrAfter: notBefore)
        }
        return slot
    }

    /// The first whole multiple of `interval` strictly after `time`.
    static func slot(of interval: Duration, after time: Duration) -> Duration {
        let step = max(1, interval.nanoseconds)
        let count = max(0, time.nanoseconds) / step + 1
        return .nanoseconds(count.multipliedReportingOverflow(by: step).partialValue)
    }

    /// The first whole multiple of `interval` at or after `time`.
    static func slot(of interval: Duration, atOrAfter time: Duration) -> Duration {
        let step = max(1, interval.nanoseconds)
        let nanoseconds = max(0, time.nanoseconds)
        let count = nanoseconds / step + (nanoseconds % step == 0 ? 0 : 1)
        return .nanoseconds(count.multipliedReportingOverflow(by: step).partialValue)
    }

    /// The last whole multiple of `interval` at or before `time`.
    static func slot(of interval: Duration, atOrBefore time: Duration) -> Duration {
        let step = max(1, interval.nanoseconds)
        return .nanoseconds(max(0, time.nanoseconds) / step * step)
    }
}

/// What one look begins under: when it began, the attention and interval in force, and what went wrong since the
/// look before it.
public struct LookStart: Sendable, Equatable {
    /// When the look began, on the continuous clock from the provider's start. Its stream moment, which stamps every
    /// event of the look, is `StreamTime.moment(afterElapsed:)` of this.
    public var elapsed: Duration

    /// The attention in force for this look.
    public var attention: Attention

    /// The interval in force from this look.
    public var interval: Duration

    /// What went wrong since the look before it, as far as the schedule can tell.
    public var causes: SpanCauses

    /// Makes the start of a look.
    public init(elapsed: Duration, attention: Attention, interval: Duration, causes: SpanCauses) {
        self.elapsed = elapsed
        self.attention = attention
        self.interval = interval
        self.causes = causes
    }
}
