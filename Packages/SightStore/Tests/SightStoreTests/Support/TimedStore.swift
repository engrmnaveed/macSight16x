// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import SightVitals

/// The metrics store and the flow store over one database, by one clock that the test moves by hand, as the app has
/// them. Sight ran at some earlier time, and starts again at `Made.time(0)`, with a wall clock that may be wrong.
struct TimedStore {
    /// The monotonic clock at `Made.time(0)`.
    static let started = 1000.0

    let flows: FlowsDatabase
    let clock: ManualStoreClock
    let metrics: MetricsStore
    let store: FlowStore
    /// The time the pipeline goes by.
    let pipeline: FlowClock

    /// Sight starts on a database it has been used on, some seconds after `Made.time(0)`, with the wall clock some
    /// seconds ahead of what it should say.
    static func make(after seconds: Double = 0, aheadBy error: Double = 0) async throws -> TimedStore {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let day = 86400.0
        let earlier = ManualStoreClock(wall: Made.time(-20 * day), monotonic: started - 20 * day)
        try await MetricsStore(database: flows.database, clock: earlier).pull(from: Self.nothing(earlier))
        let clock = ManualStoreClock(wall: Made.time(seconds + error), monotonic: started + seconds)
        return try await start(flows, clock)
    }

    /// Sight starts again, some seconds after it stopped. It may take some more to open the database.
    func relaunched(after seconds: Double, opening: Double = 0, clearing: Bool = true) async throws -> TimedStore {
        clock.advance(by: seconds)
        return try await Self.start(flows, clock, opening: opening, clearing: clearing)
    }

    private static func start(
        _ flows: FlowsDatabase,
        _ clock: ManualStoreClock,
        opening: Double = 0,
        clearing: Bool = true
    ) async throws -> TimedStore {
        let elapsed = { @Sendable in Duration.seconds(clock.now().monotonic) }
        let appStarted = elapsed()
        clock.advance(by: opening)
        let metrics = MetricsStore(database: flows.database, clock: clock)
        let store = FlowStore(database: flows.database, clock: HandClock())
        if clearing {
            try await store.scrubFarEnds(of: Made.unrelated)
        }
        let pipeline = try await metrics.flowClock(appStarted: appStarted, elapsed: elapsed, sleep: { _ in })
        return TimedStore(flows: flows, clock: clock, metrics: metrics, store: store, pipeline: pipeline)
    }

    /// A sampler that reads nothing.
    static func nothing(_ clock: ManualStoreClock) -> GeneratedProvider {
        GeneratedProvider(clock: clock, metrics: [])
    }

    /// How many seconds have gone by since `Made.time(0)`.
    var elapsed: Double {
        clock.now().monotonic - Self.started
    }

    /// Sets the wall clock some seconds ahead of what it should say.
    func setWall(aheadBy error: Double) {
        clock.setWall(Made.time(elapsed + error))
    }

    /// The minute's pull.
    func pull() async throws {
        try await metrics.pull(from: Self.nothing(clock))
    }

    /// Lets time go by, with a pull each minute.
    func pass(minutes: Int) async throws {
        for _ in 0 ..< minutes {
            clock.advance(by: 60)
            try await pull()
        }
    }

    /// A pipeline of one program that begins now, with a connection of its that stays open, or with none.
    func bench(_ flow: Int?, of program: PipelineProgram = .app(10)) async -> StoreBench {
        var bench = StoreBench(store, [program], at: elapsed, by: self)
        await bench.subscribe(flow.map { [PipelineFlow($0, program, at: elapsed)] } ?? [])
        return bench
    }

    /// Lets time go by for a pipeline, with a look every five seconds, and a pull and the jobs each minute.
    func pass(_ bench: inout StoreBench, minutes: Int) async throws {
        for _ in 0 ..< minutes {
            for _ in 0 ..< 12 {
                await bench.pass(5)
                await bench.endLook()
            }
            try await pull()
            try await runJobs()
        }
    }

    /// The times of a table's rows, in seconds after `Made.time(0)`.
    func times(_ columns: String, of table: String, where condition: String = "1") async throws -> [[Double?]] {
        let query = "SELECT \(columns) FROM \(table) WHERE \(condition) ORDER BY 1"
        return try await flows.pool.read { connection in
            try Row.fetchAll(connection, sql: query).map { row in
                row.databaseValues.map { Double.fromDatabaseValue($0).map { $0 - FlowRows.start } }
            }
        }
    }

    func number(_ query: String) async throws -> Int64? {
        try await flows.pool.read { try Int64.fetchOne($0, sql: query) }
    }

    /// Store time now, in seconds after `Made.time(0)`.
    var storeTime: Double? {
        flows.database.storeTime?.time.timeIntervalSince(Made.time(0))
    }

    /// The pipeline's time now, the same way.
    var pipelineTime: Double {
        pipeline.storeTime().timeIntervalSince(Made.time(0))
    }

    /// The store's jobs, as the app calls them.
    func runJobs() async throws {
        guard let now = flows.database.storeTime else { return }
        try await store.runJobs(at: now.time)
    }
}

/// What the flow tables hold. A row is told by what it is of and never by its number: the pipeline hands over what came
/// at one moment in no order of its own, so the numbers and the revisions of two stores are not the same.
struct StoredFlows {
    private static let queries = [
        "flow_run": "SELECT * FROM flow_run ORDER BY started, source",
        "actor": "SELECT * FROM actor ORDER BY key_kind, key",
        "session": """
        SELECT session.*, actor.key AS who FROM session JOIN actor ON actor.id = session.actor ORDER BY root_pid
        """,
        "process": """
        SELECT process.*, actor.key AS who, session.root_pid AS root FROM process
          LEFT JOIN actor ON actor.id = process.actor LEFT JOIN session ON session.id = process.session
        ORDER BY process.pid
        """,
        "destination": "SELECT * FROM destination ORDER BY key",
        "contact": """
        SELECT contact.*, actor.key AS who, destination.key AS place FROM contact
          JOIN actor ON actor.id = contact.actor JOIN destination ON destination.id = contact.destination
        ORDER BY who, place
        """,
        "flow": """
        SELECT flow.*, actor.key AS who, session.root_pid AS root, process.pid, destination.key AS place FROM flow
          JOIN actor ON actor.id = flow.actor LEFT JOIN session ON session.id = flow.session
          LEFT JOIN process ON process.id = flow.process LEFT JOIN destination ON destination.id = flow.destination
        ORDER BY connection
        """,
        "flow_gap": "SELECT * FROM flow_gap ORDER BY source, stream, start, reason",
        "flow_coverage": "SELECT * FROM flow_coverage ORDER BY run, minute",
        "flow_minute": """
        SELECT flow_minute.*, actor.key AS who, session.root_pid AS root, destination.key AS place FROM flow_minute
          JOIN actor ON actor.id = flow_minute.actor LEFT JOIN session ON session.id = flow_minute.session
          LEFT JOIN destination ON destination.id = flow_minute.destination
        ORDER BY minute, source, who, root, place
        """,
        "flow_hour": """
        SELECT flow_hour.*, actor.key AS who, session.root_pid AS root FROM flow_hour
          JOIN actor ON actor.id = flow_hour.actor LEFT JOIN session ON session.id = flow_hour.session
        ORDER BY hour, source, who, root, class
        """,
        "flow_progress": "SELECT contacts_since, erased_at, retained_on FROM flow_progress",
    ]
    private static let passedOver: Set = [
        "id", "uuid", "rev", "actor", "session", "outer", "process", "destination",
    ]

    private var rows: [String: [[(column: String, value: DatabaseValue)]]] = [:]

    init(_ database: SightDatabase) async throws {
        rows = try await database.pool.read { connection in
            try Self.queries.mapValues { query in
                try Row.fetchAll(connection, sql: query).map { row in
                    row.filter { !Self.passedOver.contains($0.0) }.map { ($0.0, $0.1) }
                }
            }
        }
    }

    func count(_ table: String) -> Int {
        rows[table]?.count ?? 0
    }

    /// What is not the same in another store, a few lines of it. Two times may be some seconds apart, and some tables
    /// may be left out.
    func differences(from other: StoredFlows, seconds: Double = 0.001, but left: Set<String> = []) -> [String] {
        rows.keys.sorted().filter { !left.contains($0) }.flatMap { table -> [String] in
            let (mine, others) = (rows[table] ?? [], other.rows[table] ?? [])
            guard mine.count == others.count else { return ["\(table): \(mine.count) rows, not \(others.count)"] }
            return zip(mine, others).enumerated().flatMap { number, pair in
                zip(pair.0, pair.1).compactMap { mine, other in
                    Self.isSame(mine.value, other.value, seconds)
                        ? nil : "\(table) \(number) \(mine.column): \(mine.value), not \(other.value)"
                }
            }
        }.prefix(12).map(\.self)
    }

    private static func isSame(_ mine: DatabaseValue, _ other: DatabaseValue, _ seconds: Double) -> Bool {
        guard case let (.double(mine), .double(other)) = (mine.storage, other.storage) else { return mine == other }
        return abs(mine - other) <= seconds
    }

    /// Each minute of coverage, by its run and its start.
    var coverage: Set<[Int64]> {
        Set((rows["flow_coverage"] ?? []).map { row in
            ["run", "minute"].compactMap { name in
                row.first { $0.column == name }.flatMap { Int64.fromDatabaseValue($0.value) }
            }
        })
    }
}
