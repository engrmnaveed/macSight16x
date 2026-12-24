// SPDX-License-Identifier: Apache-2.0

import GRDB

/// A correction of store time as it reaches what the flow tables hold: which parts of it move, whether they may, and
/// by how much each does (store.md §7).
///
/// What a run of the app wrote moves with its store time. Runs of earlier starts that stand where it would land give
/// way, where nothing says that their time is right and the clock has had time to be put right: by that clock those
/// times cannot be right. The order they are all in is kept. They move with this start from then on, and with a
/// correction forward as far as where they stood and no further, so that a clock that was believed too early costs
/// nothing.
struct StoreTimeCorrection {
    /// How long after a wall-clock time there must be no history before store time may go back to it.
    static let clearFor: Double = 2 * 86400

    /// By how many seconds what this run of the app wrote moves.
    private let seconds: Double

    /// The last provider run from before this run of the app.
    private let runsBefore: Int64

    /// What this run of the app wrote.
    private let own: StoreTimeStretch

    /// What gave way to it, the earliest first.
    private var gaveWay: [StoreTimeStretch]

    /// Moves what a run of the app wrote until a moment, and what gave way to it. Nothing is stored ahead of the clock,
    /// but the pipeline may have written since that moment was read: what it saw within a minute of it moves too. What
    /// it saw later, while the pull that corrects the clock waited, does not.
    init(_ life: StoreLife, at monotonic: Double, by seconds: Double) {
        self.seconds = seconds
        runsBefore = life.runsBefore
        own = life.written(until: monotonic, and: 60)
        gaveWay = life.gaveWay
    }

    /// The same for a correction to a wall-clock time, with the runs that give way to it.
    init(
        _ life: StoreLife,
        at monotonic: Double,
        by seconds: Double,
        to wall: Double,
        _ connection: Database
    ) throws {
        self.init(life, at: monotonic, by: seconds)
        guard seconds < 0, life.hasStood(at: monotonic) else { return }
        let statement = try connection.cachedStatement(sql: StoreSQL.unsettledInTheWay)
        var earliest = from
        while let earlier = try Double.fetchOne(
            statement,
            arguments: ["from": earliest, "seconds": seconds, "until": wall + Self.clearFor]
        ) {
            earliest = earlier
        }
        if earliest < from {
            gaveWay.insert(StoreTimeStretch(from: earliest, through: from.nextDown), at: 0)
        }
    }

    /// The earliest time that moves. What gave way and has not come back lies just before what this start wrote.
    private var from: Double {
        gaveWay.first?.from ?? own.from
    }

    // MARK: - Whether it may

    /// Whether an earlier run stands among what moves that may not move with it. Then nothing does, forward or back:
    /// store time stays off by this correction for as long as this run of the app lasts. The same is said while the
    /// last run has not been ended, which this start's pipeline does as it opens: the next pull asks again.
    func isHeld(_ connection: Database) throws -> Bool {
        let statement = try connection.cachedStatement(sql: StoreSQL.fixedAmongThem)
        let arguments: StatementArguments = [
            "from": from, "began": own.from, "through": own.through, "before": runsBefore,
        ]
        return try Bool.fetchOne(statement, arguments: arguments) ?? true
    }

    /// Whether it may all go back: nothing holds it, and nothing else stands where it would land and up to two days
    /// after a wall-clock time.
    func isClear(until wall: Double, _ connection: Database) throws -> Bool {
        try !isHeld(connection)
            && Self.isClear(from: from + seconds, until: wall, but: (from, own.through), connection)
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

    /// Moves it all, and returns what gave way and still stands before where it stood. What goes first is what the
    /// others follow, so no part lands on one that has yet to move.
    func run(_ connection: Database) throws -> [StoreTimeStretch] {
        let start = StoreTimeMove(own, by: seconds)
        let others = gaveWay.map { StoreTimeMove($0, by: min(seconds, -$0.moved)) }
        let moves = others + [start]
        for move in seconds < 0 ? moves : moves.reversed() {
            try move.run(connection)
        }
        for move in moves {
            try move.keepFirstSightings(before: runsBefore, connection)
        }
        return others.map(\.landed).filter { $0.moved < 0 }
    }
}
