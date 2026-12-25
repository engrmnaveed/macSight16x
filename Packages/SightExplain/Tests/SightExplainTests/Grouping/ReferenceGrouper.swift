// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// The grouping rules written plainly, to hold `BurstGrouper` to: no index, no queue, no ranking and no running count.
/// It keeps every record and every burst for good, seals by looking at every open burst at every step, chooses what a
/// limit seals by counting every subject's open bursts, and works each fact of a burst out again from the records in
/// it whenever it is asked. Slow, and only for tests.
struct ReferenceGrouper {
    /// A connection placed in a burst: the record that placed it, when, and the first contact it brings: the record's,
    /// or, for a move to a stricter line alone, the one it had where it was before.
    struct Joining {
        let record: ConnectionActivity
        let time: Date
        let isStart: Bool
        let firstContact: ConnectionActivity.FirstContact
    }

    /// One burst: its key, the connections in it now with the record that placed each, every placing in the order
    /// they came, and the subject of every record that came into it.
    struct Item {
        let serial: UInt64
        let actor: ActorID
        let session: SessionID?
        let account: Subject.Account
        let place: String
        let line: String
        let stopReason: ReasonCode?
        let destination: Destination
        /// The far end of the record that opened the burst, which the burst keeps.
        let remote: Observed<Endpoint>
        var subjects: [Subject] = []
        var hold: HoldFacts?
        var members: [ConnectionID] = []
        var placed: [ConnectionID: Joining] = [:]
        var joinings: [Joining] = []
        var activity: Date
        var lastOpen: Date
        var quietFrom: Date
        var gapInside = false
        var seal: Burst.Seal?

        var isHeld: Bool {
            ReferenceGrouper.kind(line) == "held"
        }

        /// Whether a record names this burst's actor, session and account.
        func isOf(_ subject: Subject) -> Bool {
            actor == subject.id && session == subject.session && account == subject.account
        }

        /// Whether another burst is of the same actor, session and account.
        func hasSubject(of other: Item) -> Bool {
            actor == other.actor && session == other.session && account == other.account
        }
    }

    let configuration: BurstGrouper.Configuration
    var items: [Item] = []
    var latestRecords: [ConnectionID: ConnectionActivity] = [:]
    var lastHolds: [ConnectionID: HoldFacts] = [:]
    /// The connections a record did not say were opened by a process on this Mac, since the record that placed them
    /// as new connections.
    var notOutbound: Set<ConnectionID> = []
    /// The connections a gap started in the life of, as far as the records told it, since the record that placed them
    /// as new connections.
    var acrossGap: Set<ConnectionID> = []
    var home: [ConnectionID: Int] = [:]
    var frontier: Date?
    var reached: Date?
    var latestGap: StreamGap?
    /// How many moves were to another subject or destination, and how many late connections were kept out of a
    /// burst's span: for the property test to show that it reaches them.
    var relocations = 0
    var alone = 0

    init(configuration: BurstGrouper.Configuration) {
        self.configuration = configuration
    }

    // MARK: Reading inputs

    mutating func apply(_ inputs: [BurstGrouper.Input]) {
        for (input, moment) in Self.ordered(inputs) {
            if case .watermark = input, let reached, moment < reached {
                continue
            }
            reached = max(reached ?? moment, moment)
            var point = moment
            if case let .connection(record) = input, !isFollowed(record.id) {
                point = record.firstSeen
            }
            if frontier.map({ point > $0 }) ?? true {
                sweep(point, readThrough: false)
                frontier = point
            }
            switch input {
            case let .connection(record):
                receive(record)
            case let .gap(gap):
                if gap.stream == .connections {
                    startGap(gap)
                }
            case .watermark:
                sweep(moment, readThrough: true)
            case .lookedOnly:
                break
            }
        }
    }

    /// The inputs by moment; then connections, gaps and watermarks; connections by identifier, an open record before
    /// one that ends; then as they came.
    static func ordered(_ inputs: [BurstGrouper.Input]) -> [(BurstGrouper.Input, Date)] {
        let timed = inputs.enumerated().compactMap { offset, input in
            moment(input).map { (offset, (input, $0)) }
        }
        return timed.sorted { first, second in
            let (one, two) = (first.1, second.1)
            if one.1 != two.1 {
                return one.1 < two.1
            }
            if rank(one.0) != rank(two.0) {
                return rank(one.0) < rank(two.0)
            }
            if case let .connection(left) = one.0, case let .connection(right) = two.0, left.id != right.id {
                return left.id.rawValue < right.id.rawValue
            }
            if case let .connection(left) = one.0, case let .connection(right) = two.0,
               (left.end == nil) != (right.end == nil)
            {
                return left.end == nil
            }
            return first.0 < second.0
        }.map(\.1)
    }

    static func moment(_ input: BurstGrouper.Input) -> Date? {
        switch input {
        case let .connection(record):
            if let end = record.end, end.time > record.lastSeen {
                return end.time
            }
            return record.lastSeen
        case let .gap(gap):
            return gap.stream == .connections ? gap.from : nil
        case let .watermark(watermark):
            if case let .known(time) = watermark.connections {
                return time
            }
            return nil
        case .lookedOnly:
            return nil
        }
    }

    static func rank(_ input: BurstGrouper.Input) -> Int {
        switch input {
        case .connection: 0
        case .gap: 1
        case .watermark: 2
        case .lookedOnly: 3
        }
    }

    /// A gap seals every open burst but a held line, which keeps that a gap fell inside it and counts its quiet again
    /// from the gap's end.
    mutating func startGap(_ gap: StreamGap) {
        for (id, record) in latestRecords where record.end == nil {
            acrossGap.insert(id)
        }
        for index in items.indices where items[index].seal == nil {
            if items[index].isHeld {
                items[index].gapInside = true
                items[index].quietFrom = max(items[index].quietFrom, gap.to)
            } else {
                items[index].seal = Burst.Seal(reason: .gap(gap.reason), time: gap.from)
            }
        }
        if latestGap.map({ $0.from <= gap.from }) ?? true {
            latestGap = gap
        }
    }

    func isFollowed(_ id: ConnectionID) -> Bool {
        latestRecords[id].map { $0.end == nil } ?? false
    }

    // MARK: Connections

    mutating func receive(_ record: ConnectionActivity) {
        let own = Self.line(record)
        let ownReason = Self.kind(own) == "stopped" ? record.reason : nil
        guard isFollowed(record.id), let index = home[record.id] else {
            notOutbound.remove(record.id)
            acrossGap.remove(record.id)
            if let gap = latestGap, record.firstSeen <= gap.from {
                acrossGap.insert(record.id)
            }
            remember(record)
            let target = place(at: record.firstSeen, record, line: own, reason: ownReason)
            join(
                record,
                into: target,
                at: record.firstSeen,
                isStart: record.firstSeenIsStart,
                contact: record.firstContact
            )
            return
        }
        remember(record)
        let item = items[index]
        // A connection keeps a stricter line than its record says, with the reason it was stopped for, unless the
        // record says it is another account's.
        let moves = record.subject.account == .another || Self.moves(from: item.line, to: own)
        let next = moves ? own : item.line
        let reason = moves ? ownReason : item.stopReason
        if item.isOf(record.subject), Self.place(record) == item.place, next == item.line {
            note(record, in: index)
            return
        }
        let sameSubjectAndPlace = item.isOf(record.subject) && Self.place(record) == item.place
        if next == item.line {
            relocations += 1
        }
        let contact = sameSubjectAndPlace ? item.placed[record.id]?.firstContact ?? record.firstContact
            : record.firstContact
        items[index].members.removeAll { $0 == record.id }
        items[index].placed[record.id] = nil
        let moment = Self.moment(.connection(record)) ?? record.lastSeen
        join(
            record,
            into: place(at: moment, record, line: next, reason: reason),
            at: moment,
            isStart: false,
            contact: contact
        )
    }

    mutating func remember(_ record: ConnectionActivity) {
        latestRecords[record.id] = record
        if !(record.direction == .known(.outbound) && record.coverage.direction != .inferred) {
            notOutbound.insert(record.id)
        }
        if let hold = record.hold {
            lastHolds[record.id] = hold
        }
    }

    mutating func join(
        _ record: ConnectionActivity,
        into index: Int,
        at time: Date,
        isStart: Bool,
        contact: ConnectionActivity.FirstContact
    ) {
        // Nothing is said of a first contact for another account's.
        let joining = Joining(
            record: record,
            time: time,
            isStart: isStart,
            firstContact: record.subject.account == .another ? .notKnown : contact
        )
        items[index].members.append(record.id)
        items[index].placed[record.id] = joining
        items[index].joinings.append(joining)
        home[record.id] = index
        if items[index].isHeld, let gap = latestGap, time <= gap.from {
            items[index].gapInside = true
        }
        note(record, in: index)
    }

    mutating func note(_ record: ConnectionActivity, in index: Int) {
        let activity = Self.moment(.connection(record)) ?? record.lastSeen
        items[index].activity = max(items[index].activity, activity)
        items[index].lastOpen = max(items[index].lastOpen, Self.lastOpen(record))
        items[index].quietFrom = max(items[index].quietFrom, activity)
        items[index].subjects.append(record.subject)
        if let hold = record.hold, hold.id == items[index].hold?.id {
            items[index].hold = hold
        }
    }
}
