// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides when the sampling provider looks, and what each look must say about the time before it.
///
/// A pure value: the provider tells it the time on its continuous clock, measured from its start, and it never reads
/// a clock. Looks fall on a grid of slots, whole multiples of the interval from the start: every five seconds, or
/// every second while either seam is watched. A change of attention takes effect from the next look, never in the
/// middle of one, and so does the interval. A change that comes before the slot then due moves it: the next look is
/// the first slot of the new interval after the last look's slot and not before the change, so from five seconds to
/// one it comes within a second. A change that comes at or after the slot then due leaves that slot, and its
/// interval, as they were: the look is due at once, and is late or not as any look is. A look is late only if it
/// began more than its slot's tolerance after the slot, and more than the slot's interval plus that tolerance after
/// the look before it began (`GapRules.lateness`). A look begins only at or after `nextDue()`: an early begin is
/// refused. The scheduler never looks several times to catch up: a look that
/// overran, or a wakeup that came late, moves the next look to the grid's next slot, and the look that follows says
/// why the span before it was lost.
public struct LookScheduler: Sendable, Equatable {
    /// The interval while someone watches connections or processes (spike S7 §4.5).
    public static let watchedInterval: Duration = .seconds(1)

    /// How many watched intervals make the background interval.
    static let backgroundMultiple = 5

    /// The interval while nobody is watching: a whole multiple of the watched interval, by construction.
    ///
    /// The two grids must be nested. Every background slot is then a watched slot too, so however attention changes
    /// back and forth, a span with no look and no gap stays within the background interval and its tolerance
    /// (6.25 s). With intervals that do not divide, such as three seconds and five, it could reach their least common
    /// multiple and a tolerance, 16.25 s (the third check of M2-00's second part).
    public static let backgroundInterval: Duration = watchedInterval * backgroundMultiple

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
    /// When the last look began, or when the provider was turned on after it: what the next look's lateness is
    /// measured from.
    private var lastBegan: Duration?
    /// When the last look ended.
    private var lastEnded: Duration?
    private var isLooking = false
    /// When the look under way began, kept apart from `lastBegan`, which turning the provider on again moves.
    private var lookStarted: Duration?
    /// The time the look under way is overdue from, fixed when the provider is turned on again during it: a switch-on
    /// moves the next look's slot and lateness, never the look under way's.
    private var lookOverdueFixed: Duration?
    /// Whether the look under way began late.
    private var lookIsLate = false
    /// When a round of the fork watch that held the look now due ended, if one did.
    private var heldUntil: Duration?
    /// When the provider was last turned on, its first time included; `nil` before.
    public private(set) var turnedOnAt: Duration?
    /// The time of a change the next look must not come before: a change of attention, or turning on again.
    private var notBefore: Duration?
    /// The slot that stays due because attention changed at or after it.
    private var keptSlot: Slot?
    private var wasSwitchedOff = false

    /// Makes a scheduler for a provider that has just started: its first look is due at once.
    public init() {}

    /// Whether a look is under way: begun and not yet ended.
    public var isLookUnderWay: Bool {
        isLooking
    }

    /// When the look under way began, from the start, or `nil` when none is under way: turning the provider off and on
    /// during it does not move it, as it does not move the moment that stamps the look's events.
    public var lookBegan: Duration? {
        isLooking ? lookStarted : nil
    }

    /// Whether the look under way began late (its start carries `overran` or `wokeLate`): the span before it is lost,
    /// and the gap for it is sent when that look completes. `false` when no look is under way.
    public var lookUnderWayIsLate: Bool {
        isLooking && lookIsLate
    }

    /// Notes that a round of the fork watch held the look that came due, and ended at `end`: the work before that
    /// look ended then, so a look late because of it says the provider fell behind (`overran`), not that it was not
    /// woken in time. The next look to begin takes it, and it is cleared then.
    public mutating func noteRoundHeldLook(until end: Duration) {
        heldUntil = max(heldUntil ?? end, end)
    }

    /// From when the provider is overdue, from the start: past this time, the look under way has not ended, or the
    /// next look has not begun, within what the schedule allows. `nil` while the provider is turned off, and before it
    /// has been turned on (`noteTurnedOn(at:)`, `switchOn(at:)`).
    ///
    /// It is the later of the next look's slot and its tolerance, and the slot's interval and its tolerance after the
    /// look before it began, or the provider was turned on (again): the two times the lateness rule (`GapRules`) needs
    /// a look's begin to pass, so a look that begins after it is late and the look after the delay sends a gap. A look
    /// under way past it has run longer than its schedule allows, as one whose reads are stuck in a system call does;
    /// its time is its own, from its own begin, and fixed if the provider is turned on again during it. With none under
    /// way, the next has not begun in time: the look before overran and the next waits for its slot, or the provider
    /// was not woken in time, or the look that came due waits behind something else. Before the first look the bound
    /// counts from the time the provider was turned on, though no gap follows: nothing came before.
    public func overdueAfter() -> Duration? {
        guard !isSwitchedOff else { return nil }
        if isLooking, let lookStarted {
            return lookOverdueFixed ?? overdue(since: lookStarted)
        }
        guard let since = lastBegan ?? turnedOnAt else { return nil }
        return overdue(since: since)
    }

    /// The later of the next look's slot and its tolerance, and its interval and tolerance after `since`.
    private func overdue(since: Duration) -> Duration {
        let slot = dueSlot
        let tolerance = GapRules.wakeTolerance(for: slot.interval)
        return max(slot.time + tolerance, since + slot.interval + tolerance)
    }

    /// The two seams' attention combined: watched when either is, with the focus of both.
    public var requestedAttention: Attention {
        connectionAttention.combined(with: processAttention)
    }

    /// The interval the last look began under, which capabilities report.
    public var intervalInForce: Duration {
        Self.interval(for: attentionInForce)
    }

    /// Notes what the connection seam asks for now. It takes effect from the next look; a slot already due stays due.
    public mutating func setConnectionAttention(_ attention: Attention, at now: Duration) {
        noteChange(at: now)
        connectionAttention = attention
    }

    /// Notes what the process seam asks for now. It takes effect from the next look; a slot already due stays due.
    public mutating func setProcessAttention(_ attention: Attention, at now: Duration) {
        noteChange(at: now)
        processAttention = attention
    }

    /// When the next look should begin, or `nil` while a look is under way or the provider is turned off.
    ///
    /// The next look's slot. After a look that ended later than that slot: at once if the end is still within the
    /// slot's tolerance, otherwise the first slot of the slot's own interval at or after the end. So a change of
    /// attention that comes at or after the time the next look was due leaves it due then, which is now: the slot it
    /// keeps due keeps its interval, and the look is not put off to the grid of the new one.
    public func nextDue() -> Duration? {
        guard !isSwitchedOff, !isLooking else { return nil }
        let slot = dueSlot
        guard let lastEnded, lastEnded > slot.time else { return slot.time }
        if lastEnded <= slot.time + GapRules.wakeTolerance(for: slot.interval) {
            return lastEnded
        }
        return Self.slot(of: slot.interval, atOrAfter: lastEnded)
    }

    /// Begins a look at `now`: the attention asked for is put in force, and the look learns what went wrong since the
    /// look before it (a late wakeup, an overrun, being turned off). A look begun while the provider is turned off
    /// turns it on.
    ///
    /// `nil`, with nothing changed, when no look may begin at `now`: one is under way, or `now` is before
    /// `nextDue()`. An early begin is refused rather than moved to the due time, since a look's time stamps what it
    /// reads: the caller reads `nextDue()` again and waits for it. `now` is the time just read from the clock, never
    /// the due time.
    public mutating func beginLook(at now: Duration) -> LookStart? {
        guard !isLooking else { return nil }
        if !isSwitchedOff, let due = nextDue(), now < due {
            return nil
        }
        let slot = dueSlot
        attentionInForce = requestedAttention
        notBefore = nil
        keptSlot = nil
        let interval = intervalInForce
        var causes: SpanCauses = []
        if lastSlot != nil {
            // A round that held this look ended the work before it later than the look before did.
            causes = GapRules.lateness(
                slot: slot.time,
                interval: slot.interval,
                began: now,
                previousBegan: lastBegan,
                previousEnded: lastEnded.map { max($0, heldUntil ?? $0) }
            )
        }
        heldUntil = nil
        lookIsLate = !causes.isDisjoint(with: [.overran, .wokeLate])
        if wasSwitchedOff || isSwitchedOff {
            causes.insert(.switchedOff)
        }
        // The look's slot is the later of the slot it was due for and the last slot of its own interval at or before
        // it. On the same grid that is the due slot for a look on time, and the grid's latest slot for a late one; a
        // look in a slot kept under another interval takes the new grid's latest slot, so the next look does not
        // follow it at once (the third check's F3).
        let ownSlot = max(slot.time, Self.slot(of: interval, atOrBefore: now))
        lastSlot = ownSlot
        lastBegan = now
        lookStarted = now
        lookOverdueFixed = nil
        isLooking = true
        isSwitchedOff = false
        wasSwitchedOff = false
        return LookStart(elapsed: now, attention: attentionInForce, interval: interval, causes: causes, slot: ownSlot)
    }

    /// Notes that the look under way ended at `now`. Nothing happens if no look is under way.
    public mutating func endLook(at now: Duration) {
        guard isLooking else { return }
        lastEnded = now
        isLooking = false
        lookStarted = nil
        lookOverdueFixed = nil
        lookIsLate = false
    }

    /// Notes that the person turned the provider off. The look after it is turned on again says so.
    public mutating func switchOff() {
        isSwitchedOff = true
        wasSwitchedOff = true
    }

    /// Notes that the provider was turned on for the first time at `now`. Its first look stays due at once; this only
    /// bounds how long that look may take to begin (`overdueAfter()`).
    public mutating func noteTurnedOn(at now: Duration) {
        turnedOnAt = now
    }

    /// Notes that the person turned the provider on again at `now`: the next look is the first slot from then, and
    /// is late or not as measured from then. A look under way keeps the time it is overdue from.
    public mutating func switchOn(at now: Duration) {
        if isLooking, lookOverdueFixed == nil, let lookStarted {
            lookOverdueFixed = overdue(since: lookStarted)
        }
        turnedOnAt = now
        isSwitchedOff = false
        notBefore = now
        keptSlot = nil
        lastBegan = now
    }
}

private extension LookScheduler {
    /// One slot on the grid of one interval.
    struct Slot: Equatable {
        var time: Duration
        var interval: Duration
    }

    /// Before a change of attention takes effect: a change at or after the slot then due leaves that slot due, with
    /// its interval; one before it moves the next slot to the first of the new interval not before the change.
    mutating func noteChange(at now: Duration) {
        guard keptSlot == nil else { return }
        let due = dueSlot
        if !isSwitchedOff, now >= due.time {
            keptSlot = due
        } else {
            notBefore = now
        }
    }

    /// The slot the next look belongs to, on the grid of the interval it was due under: the slot a change of attention
    /// left due, or else the first slot of the interval asked for after the last look's slot, and not before a change
    /// still to take effect. The first look's slot is the start.
    var dueSlot: Slot {
        if let keptSlot {
            return keptSlot
        }
        let interval = Self.interval(for: requestedAttention)
        var slot = lastSlot.map { Self.slot(of: interval, after: $0) } ?? .zero
        if let notBefore, slot < notBefore {
            slot = Self.slot(of: interval, atOrAfter: notBefore)
        }
        return Slot(time: slot, interval: interval)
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

    /// The look's own slot on the grid, from which the next is counted: a whole multiple of its interval.
    public var slot: Duration

    /// Makes the start of a look.
    public init(elapsed: Duration, attention: Attention, interval: Duration, causes: SpanCauses, slot: Duration) {
        self.elapsed = elapsed
        self.attention = attention
        self.interval = interval
        self.causes = causes
        self.slot = slot
    }
}
