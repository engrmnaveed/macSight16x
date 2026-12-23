// SPDX-License-Identifier: Apache-2.0

import GRDB

/// Deletes what is past the time it is kept for, some of it at a time, inside a transaction or a snapshot the caller
/// holds (store.md §15.11).
///
/// Every age is measured from the reference that the day's first step saves, never from a clock. Each piece of work is
/// found in the tables themselves, so one that was cut off is simply done again.
struct FlowRetention {
    /// What goes by its age alone.
    enum Expiring: CaseIterable {
        case connections, minutes, hours, coverage, gaps, sessionDetails

        /// How long it is kept, in seconds.
        var kept: Double {
            switch self {
            case .connections, .sessionDetails: 30 * 86400
            case .minutes: Double(RollUpTier.minute.kept)
            case .hours, .coverage, .gaps: Double(RollUpTier.hour.kept)
            }
        }
    }

    /// The furthest one day's work moves the reference where that deletes anything, so that a wrong clock cannot delete
    /// much at once.
    static let furthestMove: Double = 2 * 86400

    /// How many days there are to one compaction. What is deleted is overwritten at once, but not the copies of it that
    /// SQLite left in the unused parts of pages when it moved rows (store.md §15.8). Those go only with this.
    static let compactionDays: Int64 = 30

    /// The most rows one transaction deletes. A connection costs the most: seven indexes name it.
    static let connectionsAtOnce = 2500
    static let rowsAtOnce = 5000

    let connection: Database
    private let classifier: DestinationClassifier

    /// The time ages are measured from, or `nil` before the first day's work.
    let reference: Double?

    /// Every change up to this revision is in the stored roll-ups.
    private let through: Int64

    init(_ connection: Database, classifier: DestinationClassifier) throws {
        self.connection = connection
        self.classifier = classifier
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpMarks)
        guard let marks = try FlowRow.fetchOne(statement, [:]) else { throw FlowRowRefusal.missing }
        reference = try marks.optional("retention_reference")
        through = try marks.value("through")
    }

    // MARK: - The marks

    /// The UTC day whose work was last done, by its first second, or `nil` before the first.
    static func lastDay(_ connection: Database) throws -> Int64? {
        let statement = try connection.cachedStatement(sql: StoreSQL.retentionDay)
        return try FlowRow.fetchOne(statement, [:])?.optional("retained_on")
    }

    /// Moves the reference to a time: never back, and by two days at the most, or as far as deletes nothing. The first
    /// takes the time as it is.
    func save(reference time: Double) throws {
        var next = time
        if let reference {
            next = reference + Self.furthestMove
            if next < time {
                next = try max(next, furthestFree() ?? next)
            }
            next = max(reference, min(time, next))
        }
        try connection.cachedStatement(sql: StoreSQL.retentionBegin).execute(arguments: ["reference": next])
    }

    /// How far the reference may move at once, or `nil` when nothing says so. A first day's work under a clock far
    /// behind would otherwise leave it behind for as many days, and nothing would be deleted until then.
    ///
    /// Three things hold it back. Nothing that is stored may be past its time by it. And should the clock be far ahead
    /// today, neither the day whose work was last done nor the newest connection says so as well: a reference that is
    /// ahead never comes back, and would take what is stored later as soon as it ended.
    private func furthestFree() throws -> Double? {
        guard let last = try Self.lastDay(connection) else { return nil }
        let ages: FlowColumns = [
            "month": Expiring.connections.kept, "minutes": Expiring.minutes.kept, "year": Expiring.hours.kept,
        ]
        guard let row = try FlowRow.fetchOne(connection.cachedStatement(sql: StoreSQL.retentionFree), ages),
              let newest: Double = try row.optional("newest")
        else { return nil }
        let free: Double? = try row.optional("free")
        return min(free ?? newest, newest, Double(last))
    }

    /// Saves that a day's work is done. In the first of every thirty days it makes a compaction owed, if anything is
    /// old enough for some of it to have been deleted, and returns whether it did. Nothing waits for that one: what
    /// went by its age is no longer in the tables, and its copies are few.
    func save(day: Int64) throws -> Bool {
        let last = try Self.lastDay(connection)
        try connection.cachedStatement(sql: StoreSQL.retentionEnd).execute(arguments: ["day": day])
        guard let reference, last.map(Self.compactionTurn) != Self.compactionTurn(of: day) else { return false }
        let anyOld = try connection.cachedStatement(sql: StoreSQL.expiredAny)
        let cut = reference - Expiring.connections.kept
        guard try Bool.fetchOne(anyOld, arguments: ["cut": cut]) == true else { return false }
        try SightDatabase.oweCompaction(connection, for: .aged)
        return true
    }

    /// Which of the stretches of thirty days a day is in.
    private static func compactionTurn(of day: Int64) -> Int64 {
        floorDivide(day, compactionDays * 86400)
    }

    // MARK: - By age

    /// Deletes some of what is past its time. Returns whether none of it is left.
    func expire(_ kind: Expiring) throws -> Bool {
        guard let reference else { return true }
        let cut = reference - kind.kept
        switch kind {
        case .connections: return try expireConnections(before: cut)
        case .minutes: return try expireRollUps(.minute, before: cut)
        case .hours: return try expireRollUps(.hour, before: cut)
        case .coverage:
            let statement = try connection.cachedStatement(sql: StoreSQL.expiredCoverage)
            try statement.execute(arguments: ["cut": cut, "limit": Self.rowsAtOnce])
            return connection.changesCount < Self.rowsAtOnce
        case .gaps:
            try connection.cachedStatement(sql: StoreSQL.expiredGaps).execute(arguments: ["cut": cut])
            return true
        case .sessionDetails:
            try connection.cachedStatement(sql: StoreSQL.expiredSessionDetails).execute(arguments: ["cut": cut])
            return true
        }
    }

    /// What changed since the roll-ups were last made is counted first, where it was first seen as early as these: once
    /// a connection of a minute is gone, neither that minute nor its hour is made again.
    private func expireConnections(before cut: Double) throws -> Bool {
        var rollUps = try FlowRollUps(connection, classifier: classifier)
        try rollUps.renew(firstSeenBefore: cut)
        try connection.cachedStatement(sql: StoreSQL.expiredFlows)
            .execute(arguments: ["cut": cut, "through": through, "limit": Self.connectionsAtOnce])
        return connection.changesCount < Self.connectionsAtOnce
    }

    /// The oldest first, each minute and each hour whole.
    private func expireRollUps(_ tier: RollUpTier, before cut: Double) throws -> Bool {
        let (delete, left) = switch tier {
        case .minute: try (
                connection.cachedStatement(sql: StoreSQL.expiredMinutes),
                connection.cachedStatement(sql: StoreSQL.expiredMinutesLeft)
            )
        case .hour: try (
                connection.cachedStatement(sql: StoreSQL.expiredHours),
                connection.cachedStatement(sql: StoreSQL.expiredHoursLeft)
            )
        }
        try delete.execute(arguments: ["cut": cut, "limit": Self.rowsAtOnce])
        return try Bool.fetchOne(left, arguments: ["cut": cut]) != true
    }
}
