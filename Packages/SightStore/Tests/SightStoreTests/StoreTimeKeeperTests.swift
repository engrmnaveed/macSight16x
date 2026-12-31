// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// One store time for everything that writes to a database: the saved clock, what is stored and what the pipeline is
/// told always agree (store.md §7).
@Suite(.timeLimit(.minutes(25)))
struct StoreTimeKeeperTests {
    // MARK: - The first step

    @Test func `there is no store time before the clocks were read`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        #expect(flows.database.storeTime == nil)
        let clock = ManualStoreClock(wall: Made.time(5), monotonic: 1)
        let metrics = MetricsStore(database: flows.database, clock: clock)
        #expect(flows.database.storeTime == nil)
        let pipeline = try await metrics.flowClock(appStarted: .zero, elapsed: { .zero }, sleep: { _ in })
        #expect(pipeline.storeTime() == Made.time(5))
        // The first run ever has nothing to protect.
        #expect(flows.database.storeTime == StoreMoment(time: Made.time(5), isSettled: true))
        clock.advance(by: 2)
        #expect(pipeline.storeTime() == Made.time(7))
        #expect(flows.database.storeTime?.time == Made.time(7))
    }

    /// Whichever comes first takes the first step, and only that one does.
    @Test func `the pipeline's clock and the pulls go by one start`() async throws {
        let time = try await TimedStore.make(aheadBy: 3600)
        try await time.pass(minutes: 2)
        let life = time.flows.database.time.life
        let again = try await time.metrics.flowClock(appStarted: .zero, elapsed: { .zero }, sleep: { _ in })
        #expect(time.flows.database.time.life == life)
        #expect(again.storeTime() == time.pipeline.storeTime())
        time.setWall(aheadBy: 0)
        try await time.pull()
        #expect(time.storeTime == 120)
        #expect(time.pipelineTime == 3720)
        #expect(again.storeTime() == time.pipeline.storeTime())
    }

    /// The vitals' record of a start must not depend on whether the pipeline was made first.
    @Test func `the pulls store the same whether or not the pipeline's clock was asked for first`() async throws {
        var stored: [[[DatabaseValue]]] = []
        for asks in [true, false] {
            let fixture = try await StoreFixture()
            let sampler = GeneratedProvider(clock: fixture.clock, metrics: [TestSource.cpu.metric])
            for _ in 0 ..< 10 {
                fixture.clock.advance(by: 60)
                try await fixture.store.pull(from: sampler)
            }
            await fixture.store.close()
            fixture.clock.advance(by: 1200)
            let store = try await fixture.reopened()
            if asks {
                _ = try await store.flowClock(appStarted: .zero, elapsed: { .zero }, sleep: { _ in })
            }
            let next = GeneratedProvider(clock: fixture.clock, metrics: [TestSource.cpu.metric])
            for _ in 0 ..< 40 {
                fixture.clock.advance(by: 60)
                try await store.pull(from: next)
            }
            try await stored.append(store.database.pool.read { connection in
                try ["metric_1m_recent", "metric_1m", "metric_15m", "metric_gap"].flatMap { table in
                    try Row.fetchAll(connection, sql: "SELECT * FROM \(table) ORDER BY 1, 2").map {
                        Array($0.databaseValues)
                    }
                }
            })
        }
        #expect(stored[0].count > 40)
        #expect(stored[0] == stored[1])
    }

    // MARK: - What the pipeline is told

    /// Whatever the wall clock does, and past the end of the window.
    @Test(arguments: UInt64(0) ..< 5)
    func `the pipeline's time never goes back and never jumps`(seed: UInt64) async throws {
        let time = try await TimedStore.make()
        var random = SeededGenerator(state: seed)
        var last = time.pipelineTime
        for _ in 0 ..< 200 {
            let seconds = Double.random(in: 0 ... 30, using: &random)
            time.clock.advance(by: seconds)
            if Int.random(in: 0 ..< 4, using: &random) == 0 {
                time.setWall(aheadBy: .random(in: -100_000 ... 100_000, using: &random))
            }
            if Bool.random(using: &random) {
                try await time.pull()
            }
            let now = time.pipelineTime
            #expect(now >= last)
            // Once it is settled, store time may take in a minute an hour of the wall clock's difference.
            #expect(now <= last + seconds + 60)
            last = now
        }
    }

    @Test func `what a run left open is given in the pipeline's time, and ends where it is stored`() async throws {
        let time = try await TimedStore.make(aheadBy: 7200)
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        await bench.commit()
        let before = try await time.store.leftOpen()
        #expect(before.runs.map(\.run.started) == [Made.time(7200)])
        time.setWall(aheadBy: 0)
        try await time.pull()
        #expect(try await time.times("started", of: "flow_run") == [[0]])
        #expect(try await time.store.leftOpen() == before)

        // A pipeline that begins again in the same run of the app ends it. Sight was running, and did not look.
        time.clock.advance(by: 20)
        bench = await time.bench(2)
        await bench.commit()
        #expect(try await time.times("start, finish", of: "flow_gap", where: "stream = 0") == [[180, 200]])
        #expect(try await time.number("SELECT DISTINCT reason FROM flow_gap") == GapReason.notLooking.code)
        #expect(try await time.times("started, ended", of: "flow_run") == [[0, 180], [200, nil]])
        #expect(try await time.times("first_seen, last_seen, end_time", of: "flow")[0] == [0, 180, 200])
        #expect(bench.core.counts.writesFailed == 0)
    }

    // MARK: - A write that fails

    /// The saved clock, what is stored and the time that is told change together or not at all.
    @Test(arguments: [3600.0, -3600], Refusal.allCases)
    func `a correction that cannot be written changes nothing, and the next pull does it`(
        ahead: Double,
        refusal: Refusal
    ) async throws {
        let time = try await TimedStore.make(aheadBy: ahead)
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        let (stored, life) = try await (StoredFlows(time.flows.database), time.flows.database.time.life)
        let saved = try await time.metrics.loadedProgress()
        try await refusal.begin(on: time.flows.pool)
        time.setWall(aheadBy: 0)
        await #expect(throws: StoreError.writeFailed) { try await time.pull() }
        #expect(try await StoredFlows(time.flows.database).differences(from: stored) == [])
        #expect(time.flows.database.time.life == life)
        #expect(try await time.metrics.loadedProgress() == saved)
        #expect(time.storeTime == 180 + ahead)

        try await refusal.end(on: time.flows.pool)
        try await time.pull()
        #expect(time.storeTime == 180)
        #expect(try await time.times("started", of: "flow_run") == [[0]])
        try await time.pass(&bench, minutes: 1)
        #expect(bench.core.counts.writesFailed == 0)
        #expect(try await time.times("first_seen", of: "flow") == [[0]])
        #expect(try await time.times("started, read_through", of: "flow_run") == [[0, 235]])
    }

    // MARK: - When it is settled

    @Test func `no job counts or deletes what may still move`() async throws {
        let time = try await TimedStore.make(aheadBy: 3600)
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 14)
        #expect(time.flows.database.storeTime?.isSettled == false)
        #expect(try await time.number("SELECT count(*) FROM flow_minute") == 0)
        #expect(try await time.number("SELECT retained_on FROM flow_progress") == nil)
        #expect(try await time.settled() == [0])
        time.setWall(aheadBy: 0)
        try await time.pass(&bench, minutes: 1)
        #expect(time.flows.database.storeTime?.isSettled == true)
        #expect(try #require(await time.number("SELECT count(*) FROM flow_minute")) > 0)
        #expect(try #require(await time.times("max(minute)", of: "flow_minute")[0][0]) <= 900)
        #expect(try await time.settled() == [1])

        // A run opened from now on is settled as it is opened.
        await bench.commit()
        time.clock.advance(by: 60)
        bench = await time.bench(2)
        await bench.commit()
        #expect(try await time.settled() == [1, 1])
    }

    /// What deletes connections by their age must not wait for ever on the vitals' pulls. No step of the clock that is
    /// taken after the window can move anything, whether or not one is.
    @Test func `the jobs run though no pull can be written any more`() async throws {
        let time = try await TimedStore.make()
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 2)
        try await time.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER fails BEFORE INSERT ON metric_progress BEGIN SELECT RAISE(ABORT, 'made up'); END;
            CREATE TRIGGER fails_too BEFORE UPDATE ON metric_progress BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        var minutes = 2
        while time.flows.database.storeTime?.isSettled == false, minutes < 60 {
            await bench.pass(60)
            await #expect(throws: StoreError.writeFailed) { try await time.pull() }
            try await time.runJobs()
            minutes += 1
        }
        // Twice the window: a pull that read the clock within it is over by then.
        #expect(minutes == 30)
        #expect(try #require(await time.number("SELECT count(*) FROM flow_minute")) > 0)
        #expect(try await time.number("SELECT retained_on FROM flow_progress") != nil)
    }

    @Test func `the first run ever is settled as it is opened`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let clock = ManualStoreClock(wall: Made.time(0), monotonic: TimedStore.started)
        let metrics = MetricsStore(database: flows.database, clock: clock)
        let store = FlowStore(database: flows.database, clock: HandClock())
        try await store.scrubFarEnds(of: Made.unrelated)
        let pipeline = try await metrics.flowClock(appStarted: .zero, elapsed: { .zero }, sleep: { _ in })
        let time = TimedStore(flows: flows, clock: clock, metrics: metrics, store: store, pipeline: pipeline)
        var bench = await time.bench(1)
        await bench.commit()
        #expect(try await time.settled() == [1])
        try await time.pass(&bench, minutes: 5)
        #expect(try #require(await time.number("SELECT count(*) FROM flow_minute")) > 0)
    }

    // MARK: - Erasing

    /// Either erase may take a step of the clocks or come between two of them.
    @Test(arguments: [0.0, 3600])
    func `an erase before the clock is corrected leaves one store time`(ahead: Double) async throws {
        let time = try await TimedStore.make(aheadBy: ahead)
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        let next = try #require(try await time.number("SELECT next_rev FROM flow_progress"))
        #expect(next > 1)
        let erasedAt = try #require(time.flows.database.storeTime?.time)
        _ = try await time.store.eraseActivity(at: erasedAt)
        bench.core.erase(at: bench.moment)
        await bench.subscribe([PipelineFlow(2, .app(10), at: time.elapsed)])
        // A connection is held for some seconds before it is written.
        await bench.pass(20)
        await bench.commit()
        #expect(try await time.number("SELECT next_rev FROM flow_progress") == next + 1)

        // The vitals' erase is what takes the step that corrects the time.
        time.setWall(aheadBy: 0)
        _ = try await time.metrics.eraseAll()
        #expect(time.storeTime == 200)
        #expect(try await time.times("erased_at", of: "flow_progress") == [[180]])
        #expect(try await time.times("started", of: "flow_run") == [[180]])
        #expect(try await time.times("first_seen", of: "flow") == [[180]])
        // Moving the connection takes a revision of its own.
        #expect(try await time.number("SELECT next_rev FROM flow_progress") == next + (ahead == 0 ? 1 : 2))
        #expect(try await time.store.lastErased() == Made.time(180))
        try await time.pass(&bench, minutes: 13)
        #expect(bench.core.counts.writesFailed == 0)
        // How far it was read is written as each minute begins, before the look of that second.
        #expect(try await time.times("started, read_through", of: "flow_run") == [[180, 955]])
        #expect(try #require(await time.times("min(minute)", of: "flow_minute")[0][0]) == 180)
    }
}
