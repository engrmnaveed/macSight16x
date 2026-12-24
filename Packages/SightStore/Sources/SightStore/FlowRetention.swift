// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore

/// Deletes what is past the time it is kept for, some of it at a time, inside a transaction or a snapshot the caller
/// holds (store.md §15.11).
///
/// Every age is measured from the reference that the day's first step saves, never from a clock. Each piece of work is
/// found in the tables themselves, so one that was cut off is simply done again.
struct FlowRetention {
    /// What goes by its age alone.
    enum Expiring: CaseIterable {
        /// `sessionPaths` is where the program of each session is, from the session's end on. By it a session is found
        /// whose app joins the list of browsers, so it goes after the last minute that can name a place.
        case connections, minutes, sessionPaths, hours, coverage, gaps, sessionDetails

        /// What it is, as the one list of times has it.
        var record: KeptRecord {
            switch self {
            case .connections: .connections
            case .minutes: .connectionMinutes
            case .sessionPaths: .sessionPrograms
            case .hours: .connectionHours
            case .coverage, .gaps: .coverage
            case .sessionDetails: .sessionDetails
            }
        }

        /// How long it is kept, in seconds.
        var kept: Double {
            Double(record.time.components.seconds)
        }
    }

    /// How far one day's work moves the reference on the word of the clock alone, so that a wrong clock cannot delete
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
        try storedDay(connection).map { floorDivide($0, 86400) * 86400 }
    }

    /// That day as it is saved: a second later once other work was begun, until that is done as well.
    private static func storedDay(_ connection: Database) throws -> Int64? {
        let statement = try connection.cachedStatement(sql: StoreSQL.retentionDay)
        return try FlowRow.fetchOne(statement, [:])?.optional("retained_on")
    }

    /// Moves the reference to where a day's work at a time measures ages from, and saves with it that this work has
    /// begun. The roll-ups go by the reference as well, so it is saved before anything is deleted.
    func save(reference time: Double) throws {
        let day = try Self.lastDay(connection)
        // Before the first is done, a reference is there only because it was begun.
        let isBegunAgain = try reference != nil && (day == nil || Self.storedDay(connection) != day)
        let next = try Self.reference(after: reference, at: time, isBegunAgain: isBegunAgain, runs: runs)
        try connection.cachedStatement(sql: StoreSQL.retentionBegin)
            .execute(arguments: ["reference": next, "begun": day.map { $0 + 1 }])
    }

    /// From when a day's work measures ages: never before the last one did, and at most two days after that, or after
    /// the time that Sight's own runs vouch for if that is later. The first takes the time as it is. Work that was cut
    /// off and is begun again was given its two days, and gets no more on the clock's word.
    ///
    /// With two days alone it would stay behind for as long as a clock had been behind when Sight first ran, and would
    /// fall further behind each time on a Mac on which Sight runs less than every other day.
    static func reference(
        after last: Double?,
        at time: Double,
        isBegunAgain: Bool,
        runs: () throws -> [FlowRunTimes]
    ) rethrows -> Double {
        guard let last else { return time }
        var next = isBegunAgain ? last : last + furthestMove
        if next < time, let vouched = try FlowRunTimes.vouchedTime(by: runs(), at: time) {
            next = max(next, vouched + furthestMove)
        }
        return max(last, min(time, next))
    }

    private func runs() throws -> [FlowRunTimes] {
        let statement = try connection.cachedStatement(sql: StoreSQL.retentionRuns)
        return try FlowRow.fetchAll(statement, [:]).map { row in
            try FlowRunTimes(
                source: row.value("source"),
                started: row.value("started"),
                readThrough: row.value("read_through")
            )
        }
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
        case .sessionPaths:
            try connection.cachedStatement(sql: StoreSQL.expiredSessionPaths)
                .execute(arguments: ["cut": cut, "connections_cut": reference - Expiring.connections.kept])
            return true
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
