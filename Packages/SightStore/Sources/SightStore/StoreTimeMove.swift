// SPDX-License-Identifier: Apache-2.0

import GRDB

/// Moves everything the flow tables hold from between two moments by a whole number of seconds, inside the transaction
/// that saves the clock that was corrected by it (store.md §7).
///
/// No roll-up is moved: none is made while store time may still be corrected (`FlowStore.runJobs(at:)`), and every
/// connection that moves takes a new revision, by which the next one counts it.
struct StoreTimeMove {
    /// How long after a wall-clock time there must be no history before store time may go back to it.
    static let clearFor: Double = 2 * 86400

    /// The earliest time that moves.
    private(set) var from: Double

    /// The latest one.
    let through: Double

    /// By how many seconds.
    let seconds: Double

    /// By how many minutes the coverage does, so that it stands where the minutes written after this will.
    private let minutes: Int64

    /// What a run of the app wrote until a moment, to be moved by some seconds. Nothing is stored ahead of the clock,
    /// but the pipeline may have written since that moment was read.
    init(_ life: StoreLife, at monotonic: Double, by seconds: Double) {
        from = life.storedStart
        through = life.pipelineTime(at: monotonic) + life.moved + 60
        self.seconds = seconds
        minutes = StoreLife.minutes(in: life.moved + seconds) - life.movedMinutes
    }

    // MARK: - Whether it may

    /// What a correction by some seconds, to a wall-clock time, moves: what a run of the app wrote, and what earlier
    /// ones wrote that stands in the way, where their time never settled and the clock has had time to be put right. By
    /// that clock those times cannot be right. The order they are in is kept.
    static func correcting(
        _ life: StoreLife,
        at monotonic: Double,
        by seconds: Double,
        to wall: Double,
        _ connection: Database
    ) throws -> StoreTimeMove {
        var move = StoreTimeMove(life, at: monotonic, by: seconds)
        guard seconds < 0, life.hasStood(at: monotonic) else { return move }
        let statement = try connection.cachedStatement(sql: StoreSQL.unsettledInTheWay)
        while let earlier = try Double.fetchOne(
            statement,
            arguments: ["from": move.from, "seconds": seconds, "until": wall + clearFor]
        ) {
            move.from = earlier
        }
        return move
    }

    /// Whether nothing but what moves stands where it would land, and up to two days after a wall-clock time, and
    /// nothing that moves is settled.
    func isClear(until wall: Double, _ connection: Database) throws -> Bool {
        try Self.isClear(from: from + seconds, until: wall, but: (from, through), connection)
    }

    /// Whether no run stands between a time and two days after a wall-clock time, but for those that began within
    /// `moving`.
    static func isClear(
        from landing: Double,
        until wall: Double,
        but moving: (from: Double, through: Double) = (.infinity, .infinity),
        _ connection: Database
    ) throws -> Bool {
        try Bool.fetchOne(connection.cachedStatement(sql: StoreSQL.flowsInTheWay), arguments: [
            "landing": landing, "until": wall + clearFor, "from": moving.from, "through": moving.through,
            "kept": FlowRetention.Expiring.connections.kept,
        ]) == false
    }

    // MARK: - Moving

    /// Moves it all. The next revision only ever goes up.
    func run(_ connection: Database) throws {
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

    /// Marks the runs of this stretch as settled: nothing of theirs moves any more.
    func settle(_ connection: Database) throws {
        try connection.cachedStatement(sql: StoreSQL.settleRuns).execute(arguments: ["from": from, "through": through])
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
