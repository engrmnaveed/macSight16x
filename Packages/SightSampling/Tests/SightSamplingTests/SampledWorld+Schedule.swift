// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling

/// The schedule's side of a generated world: when each look begins, and attention changing at every point of a
/// look's cycle.
extension SampledWorld {
    /// When the next look begins: at its slot, give or take, or after a sleep; attention may change on the way.
    mutating func awaitLook() -> Int64? {
        guard let due = scheduler.nextDue() else { return nil }
        var began: Int64
        if random.chance(sleeps) {
            // Asleep past the slot; on waking, attention may change at once, and the look follows.
            let wake = due.milliseconds + 2000 + Int64(random.below(120_000))
            mac.advance(to: wake, busy: true)
            changeAttention(at: wake, place: "on waking")
            began = max(wake + 1, scheduler.nextDue()?.milliseconds ?? wake)
        } else {
            // Awake: attention may change while the look is awaited, and the look comes at its slot.
            began = due.milliseconds
            if random.chance(attentionChanges) {
                let change = mac.now + Int64(random.below(Int(max(1, due.milliseconds - mac.now + 1))))
                mac.advance(to: change, busy: true)
                changeAttention(at: change, place: "while the look is awaited")
                began = max(change, scheduler.nextDue()?.milliseconds ?? change)
            }
            began += timerDelay()
            if began > due.milliseconds, random.chance(50) {
                // The timer fired late: attention may change after the slot, before the look begins.
                let change = due.milliseconds + Int64(random.below(Int(began - due.milliseconds)))
                mac.advance(to: change, busy: true)
                changeAttention(at: change, place: "after the slot, before the look", always: random.chance(50))
                began = max(began, scheduler.nextDue()?.milliseconds ?? began)
            }
        }
        return began
    }

    /// With no change of attention since a look began, the next look is not due before the first slot of the look's
    /// interval after its begin: no read follows a look at once (the third check's F3). After an overrun the next
    /// look may come at once, but that is after its slot.
    mutating func checkNoReadAtOnce(began: Int64, interval: Duration) {
        guard plainSchedule.events.isEmpty, let due = scheduler.nextDue()?.milliseconds else { return }
        let step = interval.milliseconds
        if due < (began / step + 1) * step {
            mismatches.append("seed \(seed), look \(looks): the next look is due before the next slot after this one")
        }
    }

    /// How late the timer fires: a little; now and then up to the slot's tolerance; or by up to one and a half
    /// intervals.
    mutating func timerDelay() -> Int64 {
        let interval = connectionAttention.isWatched || processAttention.isWatched ? 1000 : 5000
        if random.chance(timerDelays) {
            cases.insert("the timer fired late")
            return Int64(random.below(interval * 3 / 2))
        }
        if random.chance(10) {
            cases.insert("the timer fired late, within the tolerance")
            return Int64(random.below(interval / 4 + 1))
        }
        return Int64(random.below(150))
    }

    /// Both directions of the gap rule, for a look after the one before (not the first, not after being turned off):
    /// no gap over a span no longer than the slot's interval and its tolerance, and no look without one that began
    /// more than that after the later of the look before and the change of attention that set its slot.
    mutating func checkSpan(_ start: LookStart, _ judgement: PlainSchedule.Judgement, began: Int64) {
        guard let reference = judgement.reference, !start.causes.contains(.switchedOff) else { return }
        let place = "seed \(seed), look \(looks)"
        let tolerance = judgement.interval / 4
        let bound = judgement.interval + tolerance
        let isLate = !start.causes.isDisjoint(with: [.overran, .wokeLate])
        if isLate, began - reference <= bound {
            mismatches.append("\(place): a gap over a span no longer than the interval and its tolerance")
        }
        if !isLate, began - max(reference, judgement.movedAt ?? reference) > bound {
            mismatches.append("\(place): a span longer than the interval and its tolerance, with no gap")
        }
        if !isLate, began > judgement.slot + tolerance {
            cases.insert("late for its slot, not for the look before")
        }
        if !isLate, began - reference > bound {
            cases.insert("on time after a speed-up, longer than its interval after the look before")
        }
    }

    /// The causes a plain reason stands for.
    static func causes(_ reason: GapReason?) -> SpanCauses {
        switch reason {
        case .switchedOff: .switchedOff
        case .fellBehind: .overran
        case .notRunning: .wokeLate
        default: []
        }
    }

    /// Now and then, or `always`, one of the seams asks for something else at `time`.
    mutating func changeAttention(at time: Int64, place: String, always: Bool = false) {
        guard always || random.chance(attentionChanges) else { return }
        let attention = Attention(isWatched: random.chance(50), focus: random.chance(30) ? [Fixture.key(9)] : [])
        if random.chance(50) {
            connectionAttention = attention
            scheduler.setConnectionAttention(attention, at: .milliseconds(time))
        } else {
            processAttention = attention
            scheduler.setProcessAttention(attention, at: .milliseconds(time))
        }
        let interval = (connectionAttention.isWatched || processAttention.isWatched) ? 1000 : 5000
        plainSchedule.changed(at: time, interval: Int64(interval))
        cases.insert("attention changed \(place)")
    }

    /// Now and then a timer fires before the look is due: the begin is refused, and the scheduler is left as it was.
    mutating func tryEarlyBeginNowAndThen() {
        guard let due = scheduler.nextDue()?.milliseconds, due > 0, random.chance(10) else { return }
        let early = max(0, due - 1 - Int64(random.below(Int(min(due, 2000)))))
        let before = scheduler
        if scheduler.beginLook(at: .milliseconds(early)) != nil || scheduler != before {
            mismatches.append("seed \(seed), look \(looks): a begin before the look was due was not refused")
        }
        cases.insert("a timer fired before the look was due")
    }

    mutating func switchOffNowAndThen() {
        guard random.chance(2) else { return }
        scheduler.switchOff()
        mac.advance(to: mac.now + 3000 + Int64(random.below(60000)), busy: false)
        scheduler.switchOn(at: .milliseconds(mac.now))
        plainSchedule.switchedOn(at: mac.now)
        cases.insert("switched off and on")
    }
}
