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
        if let slot = index.index(forKey: record.id) {
            let member = index.values[slot]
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
            states.change(target) { $0.untracked += 1 }
        }
        settle(target)
    }

    private mutating func update(_ member: OpenConnection, with record: ConnectionActivity) {
        guard let key = states.read(member.burst, \.key) else {
            index[record.id] = nil
            return
        }
        let line = BurstKey.Line(record)
        if key.line.movesTo(line) {
            move(member, with: record, from: key, to: line)
            return
        }
        var member = member
        let before = member.share
        member.share.update(record)
        states.change(member.burst) { $0.replace(before, with: member.share, from: record) }
        member.lastSeen = record.lastSeen
        member.interval = record.interval
        if record.end == nil {
            index[record.id] = member
        } else {
            states.change(member.burst) { $0.openMembers.remove(record.id) }
            index[record.id] = nil
        }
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
        states.change(source) { state in
            state.count(member.share, -1)
            state.openMembers.remove(record.id)
        }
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
        if let id = open[key] {
            let refused = states.read(id) { state in
                state.accepts(share.sighting.time, configuration) ? nil : state.dueSeal(configuration)
            }
            guard let due = refused.flatMap(\.self) else { return id }
            seal(id, due)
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
        let configuration = configuration
        let moved = states.change(id) { state -> BurstState? in
            let earliest = state.earliest
            state.admit(share, from: record)
            if isOpen {
                state.openMembers.insert(record.id)
            }
            return state.seal == nil && state.earliest != earliest ? state : nil
        }
        // Rare: a connection reported after it was first seen, earlier than any in the burst.
        if let state = moved.flatMap(\.self) {
            pushSpan(state.spanDeadline(configuration), id)
            let group = state.key.group
            if let slot = groups[group]?.firstIndex(where: { $0.burst == id }) {
                groups[group]?[slot] = DeadlineQueue.Entry(time: state.earliest.time, burst: id)
            }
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
        states.insert(state)
        if seal == nil {
            open[key] = id
            groups[key.group, default: []].append(DeadlineQueue.Entry(time: state.earliest.time, burst: id))
            pushSpan(state.spanDeadline(configuration), id)
        }
        return id
    }

    private mutating func pushSpan(_ deadline: Date, _ id: BurstID) {
        spanQueue.push(DeadlineQueue.Entry(time: deadline, burst: id))
        if spanQueue.count > 2 * open.count + 64 {
            spanQueue.rebuild(open.values.compactMap { id in
                states.read(id) { DeadlineQueue.Entry(time: $0.spanDeadline(configuration), burst: id) }
            })
        }
    }

    /// Seals the oldest open burst of a subject and class at its limit, and the oldest of all at the limit in all.
    private mutating func makeRoom(in group: BurstKey.Group, at time: Date) {
        let seal = Burst.Seal(reason: .limit, time: time)
        if let members = groups[group], members.count >= configuration.openBurstsPerSubjectAndClass,
           let oldest = members.min(by: { $0.comesBefore($1) })
        {
            self.seal(oldest.burst, seal)
        }
        if open.count >= configuration.openBursts, let oldest = oldestOpen() {
            self.seal(oldest, seal)
        }
    }

    /// The open burst with the earliest first sighting, the first opened among equals: the first live entry of the
    /// span queue, where every open burst has one.
    private mutating func oldestOpen() -> BurstID? {
        while let entry = spanQueue.first {
            // As in `sweep`, the check of the entry's time cannot fail while a first sighting only moves earlier.
            if states.read(entry.burst, { $0.seal == nil && $0.spanDeadline(configuration) == entry.time }) == true {
                return entry.burst
            }
            spanQueue.popFirst()
        }
        return nil
    }
}
