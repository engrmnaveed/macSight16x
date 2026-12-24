// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// Lives whose starts come to stand among the runs of earlier ones: a clock is set to just before one of those as
/// often as not, and Sight is off for some seconds or for as long as a clock was wrong.
extension StoreTimeLivesTests {
    private static let day = 86400.0
    private static let errors: [Double] = [
        0, 0, 0, 0, 0, 3, -3, 40, -40, 600, -600, 3600, -3600, 7200, day, -2.5 * day, 3 * day, -3 * day,
        3 * day + 900, 3 * day - 900,
    ]
    private static let pauses: [Double] = [
        5, 30, 60, 120, 600, 3600, day, 3 * day, 3 * day - 600, 3 * day + 300,
    ]

    /// What no stored row may be, with how many are.
    private static let rules = [
        "connections from before their run": """
        SELECT count(*) FROM flow JOIN flow_run ON flow_run.id = flow.run
        WHERE flow.first_seen < flow_run.started - 0.01
        """,
        // Until the next start has ended a run, a crash can leave what was stored while one more was held, and what was
        // looked at in the last quarter minute.
        "connections from after their run": """
        SELECT count(*) FROM flow JOIN flow_run ON flow_run.id = flow.run
        WHERE flow.first_seen > ifnull(flow_run.ended, flow_run.read_through + 31)
        """,
        // A connection that went on for long is kept when its minute no longer is.
        "minutes that do not count what is stored": """
        SELECT count(*) FROM flow_progress WHERE rolled_through_rev >= (SELECT max(rev) FROM flow)
          AND (SELECT sum(connections) FROM flow_minute)
            <> (SELECT count(*) FROM flow WHERE first_seen >= (SELECT min(minute) FROM flow_minute))
        """,
        "first sightings that come after a connection": """
        SELECT count(*) FROM flow JOIN actor ON actor.id = flow.actor JOIN process ON process.id = flow.process
          JOIN contact ON contact.actor = flow.actor AND contact.destination = flow.destination
          JOIN destination ON destination.id = flow.destination
        WHERE flow.first_seen < max(actor.first_seen, process.first_seen, contact.first_seen, destination.first_seen)
        """,
        "a first sighting that nothing shows": """
        SELECT count(*) FROM contact WHERE first_seen NOT IN (SELECT first_seen FROM flow)
        """,
    ]

    /// The times of what is settled, by its row: of each run when it began, and of each connection of one that is over
    /// when it was first and last seen.
    private static func fixed(_ time: TimedStore) async throws -> [String: [Double]] {
        try await time.flows.pool.read { connection in
            let rows = try Row.fetchAll(connection, sql: """
            SELECT 'run ' || id AS row, started AS first, started AS last FROM flow_run WHERE offset_settled = 1
            UNION ALL SELECT 'connection ' || flow.id, first_seen, last_seen
              FROM flow JOIN flow_run ON flow_run.id = flow.run WHERE offset_settled = 1 AND ended IS NOT NULL
            """)
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["row"], [$0["first"], $0["last"]]) })
        }
    }

    /// How far off a clock is set: half of the time so that it says some minutes before an earlier run began.
    private static func error(_ time: TimedStore, _ random: inout SeededGenerator) async throws -> Double {
        let began = try await time.times("started", of: "flow_run").dropLast().joined().compactMap(\.self)
        guard Bool.random(using: &random), let one = began.randomElement(using: &random) else {
            return errors.randomElement(using: &random) ?? 0
        }
        return one - .random(in: 0 ... 500, using: &random) - time.elapsed
    }

    /// In the last two a clock says, at a start, the very moment at which the run before ended.
    @Test(arguments: Array(UInt64(0) ..< 100) + [466, 825])
    func `what is settled never moves, and is counted once, where starts meet earlier ones`(
        seed: UInt64
    ) async throws {
        var random = SeededGenerator(state: seed &+ 1000)
        var time = try await TimedStore.make(aheadBy: Self.errors.randomElement(using: &random) ?? 0)
        var fixed: [String: [Double]] = [:]
        for life in 1 ... 7 {
            var bench = await time.bench(life * 100)
            try await live(life, &bench, time, &fixed, &random)
            if Bool.random(using: &random) {
                _ = await bench.quit()
            }
            time = try await time.relaunched(after: Self.pauses.randomElement(using: &random) ?? 5)
            if Int.random(in: 0 ..< 3, using: &random) == 0 {
                time.setWall(aheadBy: Self.errors.randomElement(using: &random) ?? 0)
            }
        }
    }

    /// The same where Sight crashes at the end of each life with a connection held, and the next clock says, half of
    /// the time, a moment close to what that left.
    @Test(arguments: UInt64(0) ..< 60)
    func `what a crash left never moves either, wherever the next clock says it is`(seed: UInt64) async throws {
        var random = SeededGenerator(state: seed &+ 5000)
        var time = try await TimedStore.make()
        var fixed: [String: [Double]] = [:]
        for life in 1 ... 7 {
            var bench = await time.bench(life * 100)
            try await live(life, &bench, time, &fixed, &random)
            let read = time.elapsed
            try await cutOff(life, &bench, time, &random)
            let pause = Self.pauses.randomElement(using: &random) ?? 5
            if Bool.random(using: &random), let stored = time.storeTime {
                let says = stored - time.elapsed + read + .random(in: 0 ... 12, using: &random)
                time.setWall(aheadBy: says - pause - time.elapsed)
            }
            time = try await time.relaunched(after: pause)
        }
    }

    /// Nobody can say whose a connection is, so it is held while two more are seen and stored. Then Sight is cut off,
    /// half of the time just after a pull and the jobs.
    private func cutOff(
        _ life: Int,
        _ bench: inout StoreBench,
        _ time: TimedStore,
        _ random: inout SeededGenerator
    ) async throws {
        var slow = PipelineProgram.app(11, "Slow")
        slow.knownAt = nil
        bench.programs[slow.key] = slow
        await bench.appear(PipelineFlow(life * 100 + 50, slow, at: time.elapsed))
        for number in 51 ... 52 {
            await bench.pass(Double(Int.random(in: 1 ... 6, using: &random)))
            await bench.appear(PipelineFlow(life * 100 + number, .app(10), at: time.elapsed))
        }
        await bench.commit()
        if Bool.random(using: &random) {
            try await time.pull()
            try await time.runJobs()
        }
    }

    /// Some minutes of a life, with what may never be looked for after each.
    private func live(
        _ life: Int,
        _ bench: inout StoreBench,
        _ time: TimedStore,
        _ fixed: inout [String: [Double]],
        _ random: inout SeededGenerator
    ) async throws {
        for minute in 1 ... Int.random(in: 2 ... 22, using: &random) {
            if Int.random(in: 0 ..< 5, using: &random) == 0 {
                try await time.setWall(aheadBy: Self.error(time, &random))
            }
            if Bool.random(using: &random) {
                await bench.appear(PipelineFlow(life * 100 + minute, .app(10), at: time.elapsed))
            }
            try await time.pass(&bench, minutes: 1)
            let now = try await Self.fixed(time)
            let moved = fixed.filter { now[$0.key] != $0.value }.keys.sorted()
            #expect(moved == [], "life \(life), minute \(minute)")
            fixed = now
            for (rule, query) in Self.rules {
                #expect(try await time.number(query) == 0, "\(rule): life \(life), minute \(minute)")
            }
        }
        #expect(bench.core.counts.writesFailed == 0)
        #expect(bench.core.counts.changesRefused == 0)
    }
}
