// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

extension BurstGrouper {
    /// An open connection the grouper follows: its burst, its latest sighting and what it adds to the burst.
    struct OpenConnection: Sendable {
        var burst: BurstID
        var lastSeen: Date
        var interval: Duration?
        var share: BurstShare
    }

    /// Takes in a connection's record: a new connection, or a change or the end of one it follows.
    mutating func receive(_ record: ConnectionActivity) {
        if let member = index[record.id] {
            update(member, with: record)
        } else {
            admitNew(record)
        }
    }

    private mutating func admitNew(_ record: ConnectionActivity) {
        let share = BurstShare(record)
        let target = place(share, key: BurstKey(record), record: record)
        let follows = record.end == nil && index.count < Self.openConnectionLimit
        admit(share, from: record, into: target, isOpen: follows)
        if follows {
            index[record.id] = OpenConnection(
                burst: target,
                lastSeen: record.lastSeen,
                interval: record.interval,
                share: share
            )
        } else if record.end == nil {
            states[target]?.untracked += 1
        }
        settle(target)
    }

    private mutating func update(_ member: OpenConnection, with record: ConnectionActivity) {
        guard var state = states[member.burst] else {
            index[record.id] = nil
            return
        }
        let line = BurstKey.Line(record)
        if state.key.line.movesTo(line) {
            move(member, with: record, from: state.key, to: line)
            return
        }
        var member = member
        state.count(member.share, -1)
        member.share.update(record)
        state.count(member.share, 1)
        state.note(record)
        member.lastSeen = record.lastSeen
        member.interval = record.interval
        if record.end == nil {
            index[record.id] = member
        } else {
            state.openMembers.remove(record.id)
            index[record.id] = nil
        }
        states[member.burst] = state
        settle(member.burst)
    }

    /// Moves an open connection to the burst of a stricter line.
    private mutating func move(
        _ member: OpenConnection,
        with record: ConnectionActivity,
        from key: BurstKey,
        to line: BurstKey.Line
    ) {
        let source = member.burst
        states[source]?.count(member.share, -1)
        states[source]?.openMembers.remove(record.id)
        var share = member.share
        share.update(record)
        let target = place(share, key: key.moved(to: line), record: record)
        let isOpen = record.end == nil
        admit(share, from: record, into: target, isOpen: isOpen)
        if isOpen {
            index[record.id] = OpenConnection(
                burst: target,
                lastSeen: record.lastSeen,
                interval: record.interval,
                share: share
            )
        } else {
            index[record.id] = nil
        }
        settle(source)
        settle(target)
    }

    /// The burst a connection goes into: its key's open burst if it takes it, or a new one.
    private mutating func place(_ share: BurstShare, key: BurstKey, record: ConnectionActivity) -> BurstID {
        if let gap = latestGap, share.sighting.time <= gap.from {
            let seal = Burst.Seal(reason: .gap(gap.reason), time: gap.from)
            return openBurst(key, record: record, share: share, sealedBy: seal)
        }
        if let id = open[key], let state = states[id] {
            if state.accepts(share.sighting.time, configuration) {
                return id
            }
            seal(id, state.dueSeal(configuration))
        }
        return openBurst(key, record: record, share: share, sealedBy: nil)
    }

    /// Counts a connection in a burst, and keeps the burst's place in the span queue if its first sighting moved.
    private mutating func admit(
        _ share: BurstShare,
        from record: ConnectionActivity,
        into id: BurstID,
        isOpen: Bool
    ) {
        guard var state = states[id] else { return }
        let earliest = state.earliest
        state.admit(share, from: record)
        if isOpen {
            state.openMembers.insert(record.id)
        }
        states[id] = state
        if state.seal == nil, state.earliest != earliest {
            pushSpan(state)
        }
    }

    private mutating func openBurst(
        _ key: BurstKey,
        record: ConnectionActivity,
        share: BurstShare,
        sealedBy seal: Burst.Seal?
    ) -> BurstID {
        if seal == nil {
            makeRoom(in: key.group, at: frontier ?? share.sighting.time)
        }
        let id = BurstID(serial: nextSerial)
        nextSerial += 1
        var state = BurstState(id: id, key: key, opener: record, share: share, configuration: configuration)
        state.seal = seal
        states[id] = state
        if seal == nil {
            open[key] = id
            groups[key.group, default: []].append(id)
            pushSpan(state)
        }
        return id
    }

    private mutating func pushSpan(_ state: BurstState) {
        spanQueue.push(DeadlineQueue.Entry(time: state.spanDeadline(configuration), burst: state.id))
        if spanQueue.count > 2 * open.count + 64 {
            spanQueue.rebuild(open.values.compactMap { id in
                states[id].map { DeadlineQueue.Entry(time: $0.spanDeadline(configuration), burst: id) }
            })
        }
    }

    /// Seals the oldest open burst of a subject and class at its limit, and the oldest of all at the limit in all.
    private mutating func makeRoom(in group: BurstKey.Group, at time: Date) {
        let seal = Burst.Seal(reason: .limit, time: time)
        if let members = groups[group], members.count >= configuration.openBurstsPerSubjectAndClass {
            let oldest = members.compactMap { states[$0] }.min { first, second in
                first.earliest.time < second.earliest.time
                    || (first.earliest.time == second.earliest.time && first.id < second.id)
            }
            if let oldest {
                self.seal(oldest.id, seal)
            }
        }
        if open.count >= configuration.openBursts, let oldest = oldestOpen() {
            self.seal(oldest, seal)
        }
    }

    /// The open burst with the earliest first sighting, the first opened among equals: the first live entry of the
    /// span queue, where every open burst has one.
    private mutating func oldestOpen() -> BurstID? {
        while let entry = spanQueue.first {
            if let state = states[entry.burst], state.seal == nil,
               state.spanDeadline(configuration) == entry.time
            {
                return entry.burst
            }
            spanQueue.popFirst()
        }
        return nil
    }
}
