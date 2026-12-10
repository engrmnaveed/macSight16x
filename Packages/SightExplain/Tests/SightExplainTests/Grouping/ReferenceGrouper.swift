// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// The grouping rules written plainly, to hold `BurstGrouper` to: no index, no queue and no running count. It keeps
/// every record and every burst for good, seals by looking at every open burst at every step, and works each fact of a
/// burst out again from the connections in it whenever it is asked. Slow, and only for tests.
struct ReferenceGrouper {
    /// One burst: its key, the connections in it now, and every connection that has been in it, in the order they
    /// came.
    struct Item {
        let serial: UInt64
        let actor: ActorID
        let session: SessionID?
        let place: String
        let line: String
        let stopReason: ReasonCode?
        let destination: Destination
        var subject: Subject
        var hold: HoldFacts?
        var members: [ConnectionID] = []
        var everJoined: [ConnectionID] = []
        var activity: Date
        var seal: Burst.Seal?
    }

    let configuration: BurstGrouper.Configuration
    var items: [Item] = []
    var firstRecords: [ConnectionID: ConnectionActivity] = [:]
    var latestRecords: [ConnectionID: ConnectionActivity] = [:]
    var lastHolds: [ConnectionID: HoldFacts] = [:]
    var home: [ConnectionID: Int] = [:]
    var frontier: Date?
    var latestGap: ObservationGap?

    init(configuration: BurstGrouper.Configuration) {
        self.configuration = configuration
    }

    // MARK: Reading inputs

    mutating func apply(_ inputs: [BurstGrouper.Input]) {
        for (input, moment) in Self.ordered(inputs) {
            var point = moment
            if case let .connection(record) = input, !isFollowed(record.id) {
                point = record.firstSeen
            }
            if frontier.map({ point > $0 }) ?? true {
                sweep(point, inclusive: false)
                frontier = point
            }
            switch input {
            case let .connection(record):
                receive(record)
            case let .gap(gap):
                if gap.stream == .connections {
                    startGap(gap.gap)
                }
            case .watermark:
                sweep(moment, inclusive: true)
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

    mutating func startGap(_ gap: ObservationGap) {
        for index in items.indices where items[index].seal == nil {
            items[index].seal = Burst.Seal(reason: .gap(gap.reason), time: gap.from)
        }
        if latestGap.map({ $0.from <= gap.from }) ?? true {
            latestGap = gap
        }
    }

    static func moment(_ input: BurstGrouper.Input) -> Date? {
        switch input {
        case let .connection(record):
            if let end = record.end, end.time > record.lastSeen {
                return end.time
            }
            return record.lastSeen
        case let .gap(gap):
            return gap.stream == .connections ? gap.gap.from : nil
        case let .watermark(watermark):
            if case let .known(time) = watermark.connections {
                return time
            }
            return nil
        }
    }

    static func rank(_ input: BurstGrouper.Input) -> Int {
        switch input {
        case .connection: 0
        case .gap: 1
        case .watermark: 2
        }
    }

    func isFollowed(_ id: ConnectionID) -> Bool {
        latestRecords[id].map { $0.end == nil } ?? false
    }

    mutating func receive(_ record: ConnectionActivity) {
        guard isFollowed(record.id), let index = home[record.id] else {
            firstRecords[record.id] = record
            latestRecords[record.id] = record
            if let hold = record.hold {
                lastHolds[record.id] = hold
            }
            join(record, into: place(
                record,
                line: Self.line(record),
                actor: record.subject.id,
                session: record.subject.session,
                place: Self.place(record)
            ))
            return
        }
        latestRecords[record.id] = record
        if let hold = record.hold {
            lastHolds[record.id] = hold
        }
        let next = Self.line(record)
        if Self.moves(from: items[index].line, to: next) {
            items[index].members.removeAll { $0 == record.id }
            let item = items[index]
            join(record, into: place(record, line: next, actor: item.actor, session: item.session, place: item.place))
        } else {
            note(record, in: index)
        }
    }

    mutating func join(_ record: ConnectionActivity, into index: Int) {
        items[index].members.append(record.id)
        items[index].everJoined.append(record.id)
        home[record.id] = index
        note(record, in: index)
    }

    mutating func note(_ record: ConnectionActivity, in index: Int) {
        let activity = Self.moment(.connection(record)) ?? record.lastSeen
        items[index].activity = max(items[index].activity, activity)
        items[index].subject = record.subject
        if let hold = record.hold, hold.id == items[index].hold?.id {
            items[index].hold = hold
        }
    }
}
