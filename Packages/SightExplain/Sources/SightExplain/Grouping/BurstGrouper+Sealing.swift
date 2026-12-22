// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

extension BurstGrouper {
    /// Seals every open burst whose seal is due by the time the stream is at `limit`: a span that ran out before it, or
    /// at it when the stream has been read through it (`readThrough`), since a connection first seen M after a burst's
    /// first sighting does not join it; and a quiet that ran out before it, since one first seen Q after a burst's last
    /// activity still joins (the lead's ruling W5).
    mutating func sweep(until limit: Date, readThrough: Bool) {
        while let entry = spanQueue.first, readThrough ? entry.time <= limit : entry.time < limit {
            spanQueue.popFirst()
            // A first sighting only ever moves earlier, so a stale entry comes after its burst's live one and is met
            // only once the burst is sealed: the check of its time cannot fail today. It stays, so that a change that
            // let a first sighting move later would not seal a burst early.
            let due = states.read(entry.burst) { state -> Burst.Seal? in
                guard state.seal == nil, state.spanDeadline(configuration) == entry.time else { return nil }
                return state.dueSeal(configuration)
            }
            if let due = due.flatMap(\.self) {
                seal(entry.burst, due)
            }
        }
        while let entry = quietQueue.first, entry.time < limit {
            quietQueue.popFirst()
            guard let step = states.read(entry.burst, { quietStep($0, entry) }) else { continue }
            switch step {
            case .none:
                break
            case .stopWatching:
                states.change(entry.burst) { $0.quietScheduled = false }
            case let .later(deadline):
                quietQueue.push(DeadlineEntry(time: deadline, burst: entry.burst))
            case let .seal(due):
                seal(entry.burst, due)
            }
        }
    }

    /// What an entry of the quiet queue means for its burst now.
    enum QuietStep {
        case none
        case stopWatching
        case later(Date)
        case seal(Burst.Seal)
    }

    func quietStep(_ state: BurstState, _ entry: DeadlineEntry) -> QuietStep {
        guard state.seal == nil else { return .none }
        guard state.openMembers.isEmpty else { return .stopWatching }
        let deadline = state.quietDeadline(configuration)
        return deadline > entry.time ? .later(deadline) : .seal(state.dueSeal(configuration))
    }

    /// Seals every open burst at the start of a gap in the connection stream, but a held line (the lead's ruling W2):
    /// the policy engine, not timing, says which connections are one hold. A held line keeps that a gap fell inside it,
    /// and its quiet is counted again from the gap's end. Every open connection keeps that the gap started while it was
    /// open (`Burst.acrossGap`), whichever burst a later record moves it to.
    mutating func startGap(_ gap: ObservationGap) {
        for slot in index.values.indices where !index.values[slot].share.acrossGap {
            index.values[slot].share.acrossGap = true
            states.change(index.values[slot].burst) { $0.acrossGap += 1 }
        }
        var held: [DeadlineEntry] = []
        let configuration = configuration
        for id in open.values.sorted() {
            guard states.read(id, \.isHeld) == true else {
                seal(id, Burst.Seal(reason: .gap(gap.reason), time: gap.from))
                continue
            }
            let quiet = states.change(id) { state -> DeadlineEntry? in
                state.gapInside = true
                state.quietFrom = max(state.quietFrom, gap.to)
                return state.quietScheduled ? DeadlineEntry(time: state.quietDeadline(configuration), burst: id) : nil
            }
            if let entry = quiet.flatMap(\.self) {
                held.append(entry)
            }
        }
        // Every burst with a span entry is sealed, and each held line with nothing open has its quiet again.
        spanQueue.removeAll()
        quietQueue.rebuild(held)
        if latestGap.map({ $0.from <= gap.from }) ?? true {
            latestGap = gap
        }
    }

    /// Seals a burst, and closes it if nothing in it is open.
    mutating func seal(_ id: BurstID, _ seal: Burst.Seal) {
        let key = states.change(id) { state -> BurstKey? in
            guard state.seal == nil else { return nil }
            state.seal = seal
            return state.key
        }
        guard let key = key.flatMap(\.self) else { return }
        if open[key] == id {
            open[key] = nil
        }
        let group = key.group
        let count = groups[group]?.count ?? 0
        if let slot = groups[group]?.firstIndex(where: { $0.burst == id }) {
            if count == 1 {
                groups[group] = nil
            } else {
                // The order of a group's entries does not matter: the oldest is found by its first sighting.
                groups[group]?.swapAt(slot, count - 1)
                groups[group]?.removeLast()
            }
        }
        refresh(key.subject)
        settle(id)
    }

    /// Closes a sealed burst with nothing open, or puts an open one with nothing open in the quiet queue.
    mutating func settle(_ id: BurstID) {
        let configuration = configuration
        let quiet = states.change(id) { state -> Date? in
            guard state.openMembers.isEmpty, state.seal == nil, !state.quietScheduled else { return nil }
            state.quietScheduled = true
            return state.quietDeadline(configuration)
        }
        if let deadline = quiet.flatMap(\.self) {
            quietQueue.push(DeadlineEntry(time: deadline, burst: id))
            if quietQueue.count > 2 * open.count + 64 {
                quietQueue.rebuild(open.values.compactMap { id in
                    states.read(id) { state in
                        state.quietScheduled
                            ? DeadlineEntry(time: state.quietDeadline(configuration), burst: id) : nil
                    }.flatMap(\.self)
                })
            }
        } else if states.read(id, { $0.seal != nil && $0.openMembers.isEmpty }) == true,
                  let state = states.remove(id)
        {
            closed.append(state.burst(talking: nil))
        }
    }

    /// Until when a burst reads as talking: open connections seen since the latest gap, by their last sighting, their
    /// provider's interval and the allowance; for as long as one stays open, if its provider has no interval.
    func talking(of state: BurstState) -> Burst.Talking? {
        var latest: Date?
        for id in state.openMembers {
            guard let member = index[id] else { continue }
            if let gap = latestGap, member.lastSeen <= gap.from {
                continue
            }
            guard let interval = member.interval else { return .whileOpen }
            let until = member.lastSeen.adding(interval).adding(configuration.talkingAllowance)
            latest = max(latest ?? until, until)
        }
        return latest.map { .through($0) }
    }
}
