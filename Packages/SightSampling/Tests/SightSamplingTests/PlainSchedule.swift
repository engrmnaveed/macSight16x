// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling

/// The schedule's lateness rule written plainly, after the fact, from a log of what happened: when each look began
/// and ended, when attention changed and to which interval, and when the provider was turned off and on. It does not
/// ask the scheduler anything.
///
/// Between two looks, time falls into stretches cut by each change. In each stretch one slot is due: the first whole
/// multiple of the stretch's interval after the slot of the look before, and not before the latest change since that
/// look began. If a stretch ends (at the next change, or at the look) more than a quarter of its interval after its
/// slot, that slot was lost: because the look before was still running then, or else because the provider did not
/// get to run. The first loss decides the reason. A span in which the provider was turned off is that, whatever else.
struct PlainSchedule {
    /// Times in milliseconds of the provider's continuous clock.
    struct Change {
        var time: Int64
        var interval: Int64
    }

    var changes: [Change] = []
    var switchedOnAt: [Int64] = []
    var lastBegan: Int64?
    var lastEnded: Int64?
    var lastSlot: Int64?
    /// The interval asked for when the provider started: nobody watching.
    var startingInterval: Int64 = 5000

    mutating func changed(at time: Int64, interval: Int64) {
        changes.append(Change(time: time, interval: interval))
    }

    mutating func switchedOn(at time: Int64) {
        switchedOnAt.append(time)
        changes.append(Change(time: time, interval: interval(at: time)))
    }

    func interval(at time: Int64) -> Int64 {
        changes.last { $0.time <= time }?.interval ?? startingInterval
    }

    static func slot(_ interval: Int64, after time: Int64) -> Int64 {
        (time / interval + 1) * interval
    }

    static func slot(_ interval: Int64, atOrAfter time: Int64) -> Int64 {
        (time + interval - 1) / interval * interval
    }

    /// What the look that begins at `began` must say about the span before it.
    mutating func begin(at began: Int64) -> GapReason? {
        defer { lastBegan = began }
        guard let lastBegan, let previousSlot = lastSlot else {
            // The first look has nothing before it to miss, but says if the provider was turned off first.
            lastSlot = firstSlot(began)
            return switchedOnAt.contains { $0 <= began } ? .switchedOff : nil
        }
        let wasOff = switchedOnAt.contains { $0 > lastBegan && $0 <= began }
        var cuts = changes.filter { $0.time > lastBegan && $0.time < began }.map(\.time)
        cuts.append(began)
        var reason: GapReason?
        var start = lastBegan
        var due: Int64 = 0
        var interval: Int64 = 0
        for end in cuts {
            interval = self.interval(at: start)
            due = Self.slot(interval, after: previousSlot)
            if let latest = changes.last(where: { $0.time > lastBegan && $0.time <= start })?.time, due < latest {
                due = Self.slot(interval, atOrAfter: latest)
            }
            let tolerance = interval / 4
            if reason == nil, end > due + tolerance, !wasOff {
                reason = (lastEnded ?? 0) > due + tolerance ? .fellBehind : .notRunning
            }
            start = end
        }
        lastSlot = began <= due + interval / 4 ? due : max(due, began / interval * interval)
        return wasOff ? .switchedOff : reason
    }

    mutating func end(at ended: Int64) {
        lastEnded = ended
    }

    /// The first look's slot: the start, or not before a change made before it.
    func firstSlot(_ began: Int64) -> Int64 {
        let interval = interval(at: began)
        var due: Int64 = 0
        if let latest = changes.last(where: { $0.time <= began })?.time, due < latest {
            due = Self.slot(interval, atOrAfter: latest)
        }
        return began <= due + interval / 4 ? due : max(due, began / interval * interval)
    }
}
