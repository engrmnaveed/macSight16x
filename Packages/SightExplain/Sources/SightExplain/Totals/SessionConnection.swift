// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// One connection of a session with its records, which say when it carried what (`SessionTraffic`).
///
/// **Of the time before a record gave it to the session, only what the ledger counts by is used.** A connection can be
/// an app's first, and whoever kept the day then held no more of it than that (`SessionRecords`). So the page says the
/// same of a day kept from read to read as of one given whole.
struct SessionConnection {
    /// The connection as the ledger has it.
    let connection: LedgerConnection

    /// Its records, in the order the ledger reads them: one at least.
    let records: [ConnectionActivity]

    /// The place among them of the first that gives it to the session.
    let firstOwn: Int

    /// The connections any record of which is given to the session a ledger's day is of.
    static func ids(in inputs: [BurstGrouper.Input], of day: LedgerDay) -> Set<ConnectionID> {
        var ids: Set<ConnectionID> = []
        for case let .connection(record) in inputs where day.scope.holds(BurstKey.Subject(record.subject)) {
            ids.insert(record.id)
        }
        return ids
    }

    /// The connections a ledger's day counts, whichever session they were given to first: whose one is, is what its
    /// latest record says.
    static func all(in inputs: [BurstGrouper.Input], of day: LedgerDay) -> [SessionConnection] {
        let ids = ids(in: inputs, of: day)
        let order = inputs.indices.compactMap { place -> BurstGrouper.Arrival? in
            guard case let .connection(record) = inputs[place], ids.contains(record.id) else { return nil }
            return BurstGrouper.Arrival(inputs[place], at: place)
        }.sorted { $0.comesBefore($1) }
        var made: [ConnectionID: LedgerConnection] = [:]
        var records: [ConnectionID: [ConnectionActivity]] = [:]
        for arrival in order {
            guard case let .connection(record) = inputs[arrival.offset] else { continue }
            if var connection = made[record.id] {
                connection.note(record)
                made[record.id] = connection
            } else {
                made[record.id] = LedgerConnection(record, start: day.start)
            }
            records[record.id, default: []].append(record)
        }
        return made.values.compactMap { connection in
            guard day.scope.holds(connection.user), connection.isOpen || connection.lastKnownOpen >= day.start
            else { return nil }
            let records = records[connection.id] ?? []
            let firstOwn = records.firstIndex { day.scope.holds(BurstKey.Subject($0.subject)) }
            return SessionConnection(connection: connection, records: records, firstOwn: firstOwn ?? 0)
        }
    }

    // MARK: When it carried what

    /// What a connection carried and when it was counted, and the times in which it may have carried more.
    struct Carried {
        /// Bytes, both ways together, and the moment of the count that gave them.
        var parts: [(time: Date, bytes: UInt128)] = []
        /// Times in which something may have moved that is in no part.
        var doubts: [(from: Date, to: Date)] = []

        /// Takes in what moved from one count to the next: a part where they are no more than `length` seconds apart,
        /// and otherwise a doubt. `false` when a count went back.
        fileprivate mutating func add(from one: Count, to next: Count, within length: TimeInterval) -> Bool {
            guard next.bytes.sent >= one.bytes.sent, next.bytes.received >= one.bytes.received else { return false }
            let moved = UInt128(next.bytes.sent - one.bytes.sent) + UInt128(next.bytes.received - one.bytes.received)
            let isPlaced = next.time.timeIntervalSince(one.time) <= length
            if moved > 0, isPlaced {
                parts.append((next.time, moved))
            }
            if moved > 0 && !isPlaced || !next.isWhole {
                doubts.append((one.time, next.time))
            }
            return true
        }
    }

    /// A count, the moment it was read, and whether its source counts everything.
    fileprivate struct Count {
        let time: Date
        let bytes: ByteCounts
        var isWhole = true
    }

    /// What it carried in the day that began at `start`, by the rules its total goes by (`LedgerCount`). `now` ends the
    /// time of one still open. What moved between two counts that are more than `length` seconds apart is a doubt.
    ///
    /// The counts of the time before it was the session's are passed over, so what moved in it is one step, up to the
    /// session's first count.
    func carried(since start: Date, until now: Date, within length: TimeInterval) -> Carried {
        guard let first = records.first, let latest = records.last else { return Carried() }
        let isNew = first.firstSeen >= start
        let from = isNew ? first.earliestStart : start
        let finish = latest.end?.time ?? now
        let nothing = ByteCounts(sent: 0, received: 0)
        var carried = Carried()
        var last = isNew && first.firstSeenIsStart ? Count(time: first.firstSeen, bytes: nothing) : nil
        // What it had carried by the first count of the day is not said to have moved in it, or when.
        let before = isNew ? nothing : records.last { $0.latestActivity <= start && $0.count != nil }?.count
        let earlier = countBeforeItsOwn(from: isNew ? .distantPast : start)
        for record in records[firstOwn...] where isNew || record.latestActivity >= start {
            guard let bytes = record.count else { continue }
            let next = Count(
                time: max(last?.time ?? from, record.countedAt),
                bytes: bytes,
                isWhole: record.coverage.bytes == .exact
            )
            if let last {
                guard carried.add(from: last, to: next, within: length) else {
                    // A count that went back says nothing, and neither do those before it.
                    return Carried(doubts: [(from, finish)])
                }
            } else if let earlier, bytes.sent < earlier.sent || bytes.received < earlier.received {
                return Carried(doubts: [(from, finish)])
            } else if bytes != before || bytes != earlier ?? bytes {
                carried.doubts.append((from, next.time))
            }
            last = next
        }
        if last == nil || latest.count == nil || latest.end?.isExact == false {
            carried.doubts.append((last?.time ?? from, finish))
        }
        return carried
    }

    /// The first count given from `start` on while the connection was not the session's yet, which the day's total is
    /// counted from (`LedgerCount`).
    private func countBeforeItsOwn(from start: Date) -> ByteCounts? {
        records[..<firstOwn].first { $0.latestActivity >= start && $0.count != nil }?.count
    }

    /// From when to when it is known to have been open in the day that began at `start`. One still open is open until
    /// `now` where the source tells of every end, and until its last sighting where it only looks.
    func openTime(since start: Date, until now: Date) -> (from: Date, to: Date) {
        let isOpenNow = connection.isOpen && connection.coverage.existence == .exact
        let from = max(connection.firstSeen, start)
        return (from, max(from, isOpenNow ? now : connection.lastKnownOpen))
    }
}

private extension ConnectionActivity {
    /// The count it gives, or `nil` when it gives none.
    var count: ByteCounts? {
        guard case let .known(bytes) = LedgerCount.given(by: self) else { return nil }
        return bytes
    }

    /// The moment its count was read: its latest, or its last sighting where it was only found gone.
    var countedAt: Date {
        end?.isExact == false ? lastSeen : latestActivity
    }

    /// The earliest it can have begun: one first seen by a look had begun by then, and at most a look earlier.
    var earliestStart: Date {
        guard !firstSeenIsStart, let interval else { return firstSeen }
        return firstSeen.addingTimeInterval(-(interval / .seconds(1)))
    }
}
