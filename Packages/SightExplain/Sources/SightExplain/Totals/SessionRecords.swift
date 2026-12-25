// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The records of a day's connections that were an agent's or a bot's session's, for the page of a session and its
/// open row in Glance: they say when each carried what, which no sum does.
///
/// It does not hold every one, so that a connection open for hours does not fill it:
///
/// - Of records one after another that differ only in how late their connection was seen, the first and the last: the
///   others say nothing that these do not.
/// - Of an open connection that has been no session's so far, those that a day's ledger counts by, since it may yet be
///   one's: mostly the first and the last (`RecordsThatCount`). Such a connection is let go once it has ended.
///
/// **Of a connection whose latest record does not keep where it went, no earlier one says it here,** whosever it was
/// then: it went to the one place all along (`LedgerConnection` has the same rule).
struct SessionRecords: Equatable {
    /// When the day began.
    private let dayStart: Date

    /// The records of each connection that was a session's by one of them.
    private var records: [ConnectionID: [ConnectionActivity]] = [:]

    /// The records of each open connection that has been no session's so far.
    private var others: [ConnectionID: RecordsThatCount] = [:]

    /// The connections of each session, in the order they came to it.
    private var connections: [BurstKey.Subject: [ConnectionID]] = [:]

    /// How many records it holds.
    var count: Int {
        records.values.reduce(0) { $0 + $1.count } + others.values.reduce(0) { $0 + $1.records.count }
    }

    /// Holds nothing yet, for the day that began at `dayStart`.
    init(dayStart: Date) {
        self.dayStart = dayStart
    }

    /// Takes in a record of a connection, after every earlier one of the same connection.
    mutating func note(_ record: ConnectionActivity) {
        if let known = records.removeValue(forKey: record.id) {
            keep(record, after: known)
        } else if record.subject.session != nil {
            keep(record, after: others.removeValue(forKey: record.id)?.records ?? [])
        } else if record.end != nil {
            others.removeValue(forKey: record.id)
        } else if others[record.id]?.note(record) == nil {
            others[record.id] = RecordsThatCount(record, dayStart: dayStart)
        }
    }

    /// Keeps a record of a connection that is a session's or was, after those known of it.
    private mutating func keep(_ record: ConnectionActivity, after known: [ConnectionActivity]) {
        var known = known
        let user = BurstKey.Subject(record.subject)
        if record.subject.session != nil, !known.contains(where: { BurstKey.Subject($0.subject) == user }) {
            connections[user, default: []].append(record.id)
        }
        Self.add(record, to: &known)
        records[record.id] = known
    }

    /// Adds a record after those held of its connection, in place of the last if that says nothing the others do not.
    private static func add(_ record: ConnectionActivity, to known: inout [ConnectionActivity]) {
        if record.takesPlace(from: known) {
            known = known.reduce(into: []) { add($1.placeNotKept, to: &$0) }
        }
        if known.count > 1, known.suffix(2).allSatisfy({ $0.seen(at: record.lastSeen) == record }) {
            known.removeLast()
        }
        known.append(record)
    }

    /// Lets go of every place in this session's records. Some may then say no more than those beside them, and go.
    mutating func forgetPlaces(of session: BurstKey.Subject) {
        for id in connections[session] ?? [] {
            records[id] = records[id]?.reduce(into: []) { held, record in
                let isOwn = BurstKey.Subject(record.subject) == session
                Self.add(isOwn ? record.placeNotKept : record, to: &held)
            }
        }
    }

    /// The records of the connections that were this session's by one of them. Those of one connection stand in the
    /// order they came.
    func all(of session: Subject) -> [ConnectionActivity] {
        (connections[BurstKey.Subject(session)] ?? []).flatMap { records[$0] ?? [] }
    }
}

/// Of the records of one connection, those by which a day's ledger counts it: it says the same with them as with all.
///
/// With each new record, the one before it goes if the connection is the same without it (`LedgerConnection`). Of one
/// that only carries more, the first and the last stay. A record that says something no later one does stays too, as
/// what it had carried when the day began, or a far end that was not repeated.
private struct RecordsThatCount: Equatable {
    private(set) var records: [ConnectionActivity]

    /// When the day began.
    private let dayStart: Date
    /// The connection by all its records.
    private var whole: LedgerConnection
    /// The connection by the records kept but the last, or `nil` with one alone.
    private var butTheLast: LedgerConnection?

    init(_ record: ConnectionActivity, dayStart: Date) {
        records = [record]
        self.dayStart = dayStart
        whole = LedgerConnection(record, start: dayStart)
    }

    mutating func note(_ record: ConnectionActivity) {
        if record.takesPlace(from: records) {
            let earlier = records.map(\.placeNotKept)
            self = RecordsThatCount(earlier[0], dayStart: dayStart)
            earlier.dropFirst().forEach { note($0) }
        }
        var next = whole
        next.note(record)
        var without = butTheLast
        without?.note(record)
        if without == next {
            records.removeLast()
        } else {
            butTheLast = whole
        }
        whole = next
        records.append(record)
    }
}

private extension ConnectionActivity {
    /// Whether it does not keep where its connection went, and one of these earlier records of it does.
    func takesPlace(from earlier: [ConnectionActivity]) -> Bool {
        destination.naming == .notKept && earlier.contains { $0.destination.naming != .notKept }
    }

    /// The same record of a connection last seen at another moment.
    func seen(at moment: Date) -> ConnectionActivity {
        ConnectionActivity(self, lastSeen: moment)
    }

    /// It copies the parts one by one, to compare them with those of another record.
    init(_ other: ConnectionActivity, lastSeen: Date) {
        id = other.id
        subject = other.subject
        tool = other.tool
        destination = other.destination
        remote = other.remote
        direction = other.direction
        bytes = other.bytes
        firstSeen = other.firstSeen
        firstSeenIsStart = other.firstSeenIsStart
        self.lastSeen = lastSeen
        end = other.end
        firstContact = other.firstContact
        verdict = other.verdict
        reason = other.reason
        hold = other.hold
        coverage = other.coverage
        interval = other.interval
    }
}
