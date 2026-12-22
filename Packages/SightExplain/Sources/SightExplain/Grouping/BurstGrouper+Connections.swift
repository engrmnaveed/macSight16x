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
        var share = BurstShare(record)
        share.acrossGap = isBeforeGap(share.sighting.time)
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
        let next = key.following(record)
        if next != key {
            let onlyLine = next.subject == key.subject && next.destination == key.destination
            move(member, with: record, to: next, keepsFirstContact: onlyLine)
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
            leave(member.burst, record.id)
            index[record.id] = nil
        }
        settle(member.burst)
    }

    /// Moves an open connection to the burst of the key a record gave it (the lead's rulings W1 and W2): a stricter
    /// line, another subject, or another destination. It is placed at the moment of that record. A move that changes
    /// only the line keeps the connection's first contact (`BurstShare`).
    private mutating func move(
        _ member: OpenConnection,
        with record: ConnectionActivity,
        to key: BurstKey,
        keepsFirstContact: Bool
    ) {
        let source = member.burst
        states.change(source) { $0.count(member.share, -1) }
        leave(source, record.id)
        let share = BurstShare(moving: record, from: member.share, keepsFirstContact: keepsFirstContact)
        let target = place(share, key: key, record: record)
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

    /// Takes a connection out of a burst's open connections. An open held line with nothing left open becomes one a
    /// limit may seal.
    private mutating func leave(_ id: BurstID, _ connection: ConnectionID) {
        let idle = states.change(id) { state -> BurstKey.Subject? in
            state.openMembers.remove(connection)
            return state.isHeld && state.seal == nil && state.openMembers.isEmpty ? state.key.subject : nil
        }
        if let subject = idle.flatMap(\.self) {
            refresh(subject)
        }
    }

    /// How a burst takes a connection placed at a time.
    private enum Placement {
        /// It joins.
        case join
        /// The burst no longer takes connections, and is sealed so.
        case refuse(Burst.Seal)
        /// The connection would spread the burst over its span: it has a burst of its own, sealed so (W4).
        case alone(Burst.Seal)
    }

    /// The burst a connection goes into: its key's open burst if it takes it, or a new one.
    private mutating func place(_ share: BurstShare, key: BurstKey, record: ConnectionActivity) -> BurstID {
        let time = share.sighting.time
        let isHeld = key.line.kind == .held
        if !isHeld, let gap = latestGap, time <= gap.from {
            let seal = Burst.Seal(reason: .gap(gap.reason), time: gap.from)
            return openBurst(key, record: record, share: share, sealedBy: seal)
        }
        var target: BurstID?
        if let id = open[key] {
            let configuration = configuration
            let placement = states.read(id) { state -> Placement in
                guard state.accepts(time, configuration) else { return .refuse(state.dueSeal(configuration)) }
                guard isHeld || state.keepsSpan(with: time, configuration) else {
                    return .alone(Burst.Seal(reason: .span, time: time.adding(configuration.span)))
                }
                return .join
            }
            switch placement {
            case .join, nil:
                target = id
            case let .refuse(due):
                seal(id, due)
            case let .alone(seal):
                return openBurst(key, record: record, share: share, sealedBy: seal)
            }
        }
        let id = target ?? openBurst(key, record: record, share: share, sealedBy: nil)
        if isHeld, isBeforeGap(time) {
            states.change(id) { $0.gapInside = true }
        }
        return id
    }

    /// Whether a time is at or before the start of the latest gap read.
    private func isBeforeGap(_ time: Date) -> Bool {
        latestGap.map { time <= $0.from } ?? false
    }

    /// Counts a connection in a burst, and keeps the burst's place in the queues and the ranking when its first
    /// sighting moved or, for an open held line, when it has an open connection again.
    private mutating func admit(
        _ share: BurstShare,
        from record: ConnectionActivity,
        into id: BurstID,
        isOpen: Bool
    ) {
        let placed = states.change(id) { state -> (key: BurstKey, earliest: Date)? in
            let earliest = state.earliest
            let wasIdle = state.openMembers.isEmpty
            state.admit(share, from: record)
            if isOpen {
                state.openMembers.insert(record.id)
            }
            let busy = state.isHeld && wasIdle && isOpen
            return state.seal == nil && (state.earliest != earliest || busy) ? (state.key, state.earliest.time) : nil
        }
        guard let burst = placed.flatMap(\.self) else { return }
        if burst.key.line.kind != .held {
            pushSpan(burst.earliest.adding(configuration.span), id)
        }
        let group = burst.key.group
        if let slot = groups[group]?.firstIndex(where: { $0.burst == id }) {
            groups[group]?[slot] = DeadlineEntry(time: burst.earliest, burst: id)
        }
        refresh(burst.key.subject)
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
            groups[key.group, default: []].append(DeadlineEntry(time: state.earliest.time, burst: id))
            if !state.isHeld {
                pushSpan(state.spanDeadline(configuration), id)
            }
            refresh(key.subject)
        }
        return id
    }

    private mutating func pushSpan(_ deadline: Date, _ id: BurstID) {
        spanQueue.push(DeadlineEntry(time: deadline, burst: id))
        if spanQueue.count > 2 * open.count + 64 {
            spanQueue.rebuild(open.values.compactMap { id in
                states.read(id) { $0.isHeld ? nil : DeadlineEntry(time: $0.spanDeadline(configuration), burst: id) }
                    .flatMap(\.self)
            })
        }
    }
}
