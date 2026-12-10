// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling

/// The schedule's lateness rule written plainly, from a log of what happened: when each look began and ended, each
/// change of attention and the interval it asked for, and each time the provider was turned on. It does not ask the
/// scheduler anything.
///
/// Each look has one slot, on the grid of one interval. After a look, the next slot is the first whole multiple of the
/// interval asked for after that look's slot. Then, in the order they came:
/// - a change of attention before the slot then due moves it, to the first multiple of the new interval after the
///   look's slot and not before the change;
/// - a change at or after the slot then due leaves that slot, and its interval, as they were;
/// - turning the provider on moves it to the first multiple at or after that moment.
///
/// A look is late if it began more than a quarter of its slot's interval after the slot, and more than that interval
/// and a quarter after the look before it began (or after the provider was turned on). It is late because the look
/// before was still running at the slot plus the quarter, or else because the provider did not get to run. A span in
/// which the provider was turned off is that, whatever else. A provider's first look is never late. A look's own slot,
/// from which the next is counted, is the later of the slot it was due for and the last multiple of the interval it
/// began under at or before its begin.
struct PlainSchedule {
    /// Something that happened between two looks. Times in milliseconds of the provider's continuous clock.
    enum Event {
        case changed(time: Int64, interval: Int64)
        case switchedOn(time: Int64)
    }

    /// What the plain rule found for one look.
    struct Judgement {
        var reason: GapReason?
        /// The look's slot and the interval of its grid.
        var slot: Int64
        var interval: Int64
        /// When the span the look must account for began: the look before, or the provider being turned on.
        var reference: Int64?
        /// The latest change since the look before that moved the slot, if any.
        var movedAt: Int64?
    }

    /// What happened since the last look began, in order.
    var events: [Event] = []
    /// The interval asked for when the last look began; nobody watching at the start.
    var askedAtLastLook: Int64 = 5000
    var lastBegan: Int64?
    var lastEnded: Int64?
    var lastSlot: Int64?

    mutating func changed(at time: Int64, interval: Int64) {
        events.append(.changed(time: time, interval: interval))
    }

    mutating func switchedOn(at time: Int64) {
        events.append(.switchedOn(time: time))
    }

    static func slot(_ interval: Int64, after time: Int64) -> Int64 {
        (time / interval + 1) * interval
    }

    static func slot(_ interval: Int64, atOrAfter time: Int64) -> Int64 {
        (time + interval - 1) / interval * interval
    }

    /// The first slot of `interval` after the last look's slot, or the start before any look.
    func next(_ interval: Int64) -> Int64 {
        lastSlot.map { Self.slot(interval, after: $0) } ?? 0
    }

    /// What the look that begins at `began` must say about the span before it.
    mutating func begin(at began: Int64) -> Judgement {
        var asked = askedAtLastLook
        var judgement = Judgement(slot: next(asked), interval: asked, reference: lastBegan)
        var kept = false
        var wasOff = false
        for event in events {
            switch event {
            case let .switchedOn(time):
                wasOff = true
                kept = false
                judgement.slot = max(next(asked), Self.slot(asked, atOrAfter: time))
                judgement.interval = asked
                judgement.reference = time
                judgement.movedAt = time
            case let .changed(time, interval):
                asked = interval
                if kept || time >= judgement.slot {
                    kept = true
                } else {
                    var slot = next(interval)
                    if slot < time {
                        slot = Self.slot(interval, atOrAfter: time)
                    }
                    judgement.slot = slot
                    judgement.interval = interval
                    judgement.movedAt = time
                }
            }
        }
        let tolerance = judgement.interval / 4
        if let reference = judgement.reference, lastSlot != nil, began > judgement.slot + tolerance,
           began > reference + judgement.interval + tolerance
        {
            judgement.reason = (lastEnded ?? 0) > judgement.slot + tolerance ? .fellBehind : .notRunning
        }
        if wasOff {
            judgement.reason = .switchedOff
        }
        // The look's slot: the later of its slot and the last slot of the interval in force at or before it began.
        lastSlot = max(judgement.slot, began / asked * asked)
        lastBegan = began
        askedAtLastLook = asked
        events = []
        return judgement
    }

    mutating func end(at ended: Int64) {
        lastEnded = ended
    }
}
