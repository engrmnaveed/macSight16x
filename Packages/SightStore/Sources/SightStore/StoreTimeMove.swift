// SPDX-License-Identifier: Apache-2.0

import GRDB

/// Everything the flow tables hold from between two moments.
struct StoreTimeStretch: Sendable, Equatable {
    /// The earliest time in it.
    let from: Double

    /// The latest one.
    let through: Double

    /// By how many seconds it stands from where it was written: a whole number.
    var moved: Double = 0
}

/// Moves a stretch by a whole number of seconds, inside the transaction that saves the clock that was corrected
/// (`StoreTimeCorrection`, store.md §7).
///
/// No roll-up is moved: none is made while store time may still be corrected (`FlowStore.runJobs(at:)`), nothing moves
/// that one has counted since (`StoreTimeCorrection.isHeld(_:)`), and every connection that moves takes a new
/// revision, by which the next one counts it.
struct StoreTimeMove {
    private let from: Double
    private let through: Double

    /// By how many seconds.
    private let seconds: Double

    /// By how many minutes the coverage does, so that it stands where the minutes written after this will.
    private let minutes: Int64

    /// The stretch as it is after this.
    let landed: StoreTimeStretch

    init(_ stretch: StoreTimeStretch, by seconds: Double) {
        (from, through) = (stretch.from, stretch.through)
        self.seconds = seconds
        landed = StoreTimeStretch(
            from: stretch.from + seconds, through: stretch.through + seconds, moved: stretch.moved + seconds
        )
        minutes = StoreLife.minutes(in: landed.moved) - StoreLife.minutes(in: stretch.moved)
    }

    /// Moves it all. The next revision only ever goes up.
    func run(_ connection: Database) throws {
        guard seconds != 0 else { return }
        let columns: FlowColumns = ["from": from, "through": through, "seconds": seconds]
        try moveCoverage(connection)
        try moveGaps(connection)
        let next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        try connection.cachedStatement(sql: StoreSQL.moveFlows).execute(arguments: (columns + ["next": next]).arguments)
        let last = next + Int64(connection.changesCount)
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": last])
        try connection.cachedStatement(sql: StoreSQL.moveContacts).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveDestinations).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveActors).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveProcesses).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveSessions).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveMarks).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.moveRuns).execute(arguments: columns.arguments)
    }

    /// A start that stood before an earlier run for a while called itself the first to see what both saw, and one that
    /// goes back before an earlier run was the first. So where what moved has passed the beginning of a run from
    /// before this start, or stands around it now, what was seen first is told again by all that is stored. The same
    /// goes for a run that gave way.
    func keepFirstSightings(before runsBefore: Int64, _ connection: Database) throws {
        let (low, high) = seconds > 0 ? (from, landed.through) : (landed.through, through)
        let passed = try Bool.fetchOne(
            connection.cachedStatement(sql: StoreSQL.runPassed),
            arguments: ["before": runsBefore, "low": low, "high": high]
        )
        guard passed == true else { return }
        let names: StatementArguments = ["from": landed.from, "through": landed.through]
        try connection.cachedStatement(sql: StoreSQL.contactsFirst).execute(arguments: names)
        try connection.cachedStatement(sql: StoreSQL.destinationsFirst).execute(arguments: names)
        try connection.cachedStatement(sql: StoreSQL.processesFirst).execute(arguments: names)
        try connection.cachedStatement(sql: StoreSQL.sessionsFirst).execute(arguments: names)
        try connection.cachedStatement(sql: StoreSQL.actorsFirst).execute(arguments: names)
        try connection.cachedStatement(sql: StoreSQL.contactsSinceFirstRun).execute()
    }

    private func moveCoverage(_ connection: Database) throws {
        guard minutes != 0 else { return }
        try connection.cachedStatement(sql: StoreSQL.moveCoverageAside)
            .execute(arguments: ["from": from, "through": through, "minutes": minutes])
        try connection.cachedStatement(sql: StoreSQL.moveCoverageBack).execute()
    }

    private func moveGaps(_ connection: Database) throws {
        let gaps = try Row.fetchAll(
            connection.cachedStatement(sql: StoreSQL.gapsToMove),
            arguments: ["from": from, "through": through]
        )
        let (delete, store) = try (
            connection.cachedStatement(sql: StoreSQL.gapDelete),
            connection.cachedStatement(sql: StoreSQL.flowGapStore)
        )
        for gap in gaps {
            try delete.execute(arguments: [
                "source": gap["source"], "stream": gap["stream"], "start": gap["start"], "reason": gap["reason"],
            ])
        }
        for gap in gaps {
            let start = moved(gap["start"])
            try store.execute(arguments: [
                "source": gap["source"], "stream": gap["stream"], "start": start,
                "finish": max(moved(gap["finish"]), start), "reason": gap["reason"],
            ])
        }
    }

    private func moved(_ time: Double) -> Double {
        time >= from && time <= through ? time + seconds : time
    }
}
