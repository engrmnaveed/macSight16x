// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// When the day's deletions run, how much of them at a time, and what is left when one is cut off (store.md §15.11).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowRetentionJobTests {
    private static let day = FlowStoreFixture.day
    private static let marks = "SELECT retained_on, retention_reference - \(FlowRows.start) FROM flow_progress"

    /// Opens connections that all came and went in one minute, or a number of them in each of some minutes.
    private static func open(
        _ count: Int,
        perMinute: Int = .max,
        from first: Int = 0,
        in fixture: FlowStoreFixture
    ) async throws {
        for start in stride(from: first, to: first + count, by: 5000) {
            try await fixture.open((start ..< min(start + 5000, first + count)).map { number in
                let second = Double((number - first) / perMinute * 60)
                var flow = try MadeFlow.seen(1, at: second, to: UInt8(number % 200)).ended(at: second + 1)
                flow.identifier = Made.id(number)
                return flow
            })
        }
    }

    // MARK: - When

    @Test func `a day's work holds all its steps, what names a row before the row`() {
        #expect(FlowRetentionDay.steps == [
            .reference, .expire(.connections), .expire(.minutes), .expire(.sessionPaths), .expire(.hours),
            .expire(.coverage), .expire(.gaps), .expire(.sessionDetails), .unnamed(.contacts), .unnamed(.processes),
            .unnamed(.destinations), .unnamedWeekly, .done,
        ])
    }

    /// Weeks begin on Thursdays, as 1970 did.
    @Test func `the weekly part is in the first day's work ever and in each week's first`() {
        func isWeekly(_ day: Int64, after last: Int64?) -> Bool {
            var work = FlowRetentionDay(day * 86400, after: last.map { $0 * 86400 })
            var steps: [FlowRetentionDay.Step] = []
            while let step = work.step {
                steps.append(step)
                work.stepDone()
            }
            #expect(steps == FlowRetentionDay.steps.filter { steps.contains(.unnamedWeekly) || $0 != .unnamedWeekly })
            return steps.contains(.unnamedWeekly)
        }
        #expect(isWeekly(20000, after: nil))
        #expect(isWeekly(7, after: 6) && !isWeekly(8, after: 7) && !isWeekly(13, after: 7) && isWeekly(14, after: 13))
        #expect(isWeekly(30, after: 8) && isWeekly(6, after: 7), "a week missed, and a clock set back")
        #expect(isWeekly(0, after: -1) && !isWeekly(-1, after: -7), "before 1970")
    }

    @Test func `the work is done once a day, whatever the time of day, and after a start as before`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let today = "\(FlowRows.minute)"
        try await fixture.store.runJobs(at: Made.time(50000))
        #expect(try await fixture.rows(Self.marks) == [[today, "50000.0"]], "the work of an idle day is one call")
        try await fixture.store.runJobs(at: Made.time(80000))
        let again = FlowStore(database: fixture.flows.database)
        try await again.scrubFarEnds(of: Made.unrelated)
        try await again.runJobs(at: Made.time(85000))
        #expect(try await fixture.rows(Self.marks) == [[today, "50000.0"]])
        try await fixture.store.runJobs(at: Made.time(86399))
        #expect(try await fixture.rows(Self.marks) == [[today, "50000.0"]])
        try await fixture.store.runJobs(at: Made.time(86400))
        #expect(try await fixture.rows(Self.marks) == [["\(FlowRows.minute + 86400)", "86400.0"]])
        // Set back by three days, a clock is of another day: its work is done, and nothing is measured from it.
        try await fixture.store.runJobs(at: Made.time(-2 * 86400))
        #expect(try await fixture.rows(Self.marks) == [["\(FlowRows.minute - 2 * 86400)", "86400.0"]])
    }

    // MARK: - How much at a time

    /// The pipeline's batches wait for a transaction at the most, and what is left waits for the next call.
    @Test func `a call makes ten transactions at the most, of the roll-ups and the deletions together`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let step = FlowRetention.connectionsAtOnce
        try await Self.open(step * 12, in: fixture)
        try await fixture.rollOnly()
        // Two hours to count in one step, one step of the reference, and eight that delete.
        let left = "SELECT count(*) FROM flow"
        try await fixture.store.runJobs(at: Made.time(40 * Self.day))
        #expect(try await fixture.number(left) == step * 4)
        #expect(try await fixture.rows("SELECT retained_on FROM flow_progress") == [["NULL"]])
        try await fixture.store.runJobs(at: Made.time(40 * Self.day + 1))
        #expect(try await fixture.number(left) == 0, "the next call goes on without waiting")
    }

    /// Nothing may go that is not in the roll-ups yet.
    @Test func `nothing is deleted in a call that has not counted everything first`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let changes = FlowRollUps.connectionsPerStep * FlowStore.transactionsPerRun
        try await Self.open(changes + 1, in: fixture)
        let time = 40 * Self.day
        try await fixture.store.runJobs(at: Made.time(time))
        #expect(try await fixture.number("SELECT count(*) FROM flow") == changes + 1)
        #expect(try await fixture.rows(Self.marks) == [["NULL", "NULL"]])
        try await fixture.runDay(at: time + 60)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(try await fixture.number("SELECT sum(connections) FROM flow_hour") == changes + 1)
    }

    /// The batches of the pipeline go in between two calls, with connections as old as those that go.
    @Test func `what comes in the middle of a day's work is counted, and goes when it is`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let count = FlowRetention.connectionsAtOnce * 10
        try await Self.open(count, perMinute: 3000, in: fixture)
        try await fixture.rollOnly()
        let time = 40 * Self.day
        try await fixture.store.runJobs(at: Made.time(time))
        try #require(try await fixture.number("SELECT count(*) FROM flow") > 0)
        try await Self.open(100, from: count, in: fixture)
        try await fixture.runDay(at: time + 60)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(try await fixture.number("SELECT sum(connections) FROM flow_hour") == count, "their minute was short")
        try await fixture.runDay(at: time + Self.day)
        #expect(try await fixture.rows("SELECT id FROM destination") == [["1"]])
    }

    // MARK: - Cut off

    @Test func `a cancelled task stops after a whole step, and the next call goes on from there`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let count = FlowRetention.connectionsAtOnce * 8
        try await Self.open(count, in: fixture)
        try await fixture.rollOnly()
        let time = 40 * Self.day
        let left = "SELECT count(*) FROM flow"
        let task = Task { [store = fixture.store] in try await store.runJobs(at: Made.time(time)) }
        #expect(try await eventually { try await fixture.number(left) < count })
        task.cancel()
        _ = await task.result
        let kept = try await fixture.number(left)
        #expect(kept.isMultiple(of: FlowRetention.connectionsAtOnce))
        #expect(try await fixture.number("SELECT retained_on IS NULL FROM flow_progress") == 1)
        // A step that was cut off counts as one that failed.
        try await fixture.runDay(at: time + 600)
        #expect(try await fixture.number(left) == 0)
        #expect(try await fixture.rows(Self.marks) == [["\(FlowRows.minute + 40 * 86400)", "\(time)"]])
    }

    /// Between two steps nothing is under way that could fail, so the ten minutes are not waited for either.
    @Test(arguments: 1 ... 4)
    func `one cancelled between two steps says no error, and the next call goes on at once`(commits: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(FlowRetention.connectionsAtOnce * 3, in: fixture)
        let time = 40 * Self.day
        let store = fixture.store
        let work = Mutex<Task<Void, any Error>?>(nil)
        let observer = CommitCounter { count in
            if count == commits {
                work.withLock { $0?.cancel() }
            }
        }
        fixture.flows.pool.add(transactionObserver: observer, extent: .observerLifetime)
        let isReady = Mutex(false)
        let task = Task {
            #expect(await eventually { isReady.withLock(\.self) })
            try await store.runJobs(at: Made.time(time))
        }
        work.withLock { $0 = task }
        isReady.withLock { $0 = true }
        try await task.value
        #expect(observer.count == commits)
        #expect(try await fixture.rows("SELECT retained_on FROM flow_progress") == [["NULL"]])
        try await fixture.runDay(at: time + 1)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
    }

    @Test func `a step that fails leaves nothing, and the day goes on from it ten minutes later`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(20000, in: fixture)
        try await fixture.rollOnly()
        let time = 40 * Self.day
        try await fixture.flows.pool.write { connection in
            // The fourth step fails in the middle.
            try connection.execute(sql: """
            CREATE TRIGGER fails BEFORE DELETE ON flow WHEN (SELECT count(*) FROM flow) <= 12000
            BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        await #expect(throws: FlowSinkError.self) { try await fixture.store.runJobs(at: Made.time(time)) }
        let left = try await fixture.number("SELECT count(*) FROM flow")
        #expect(left == 20000 - 3 * FlowRetention.connectionsAtOnce, "whole steps, up to the one that failed")
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER fails") }
        try await fixture.store.runJobs(at: Made.time(time + 599))
        #expect(try await fixture.number("SELECT count(*) FROM flow") == left, "it waits")
        try await fixture.runDay(at: time + 600)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(try await fixture.rows(Self.marks) == [["\(FlowRows.minute + 40 * 86400)", "\(time)"]])
    }
}

/// Counts a database's commits, and says each as it is made.
private final class CommitCounter: TransactionObserver, Sendable {
    private let commits = Mutex(0)
    private let onCommit: @Sendable (Int) -> Void

    init(_ onCommit: @escaping @Sendable (Int) -> Void) {
        self.onCommit = onCommit
    }

    var count: Int {
        commits.withLock(\.self)
    }

    func observes(eventsOfKind _: DatabaseEventKind) -> Bool {
        false
    }

    func databaseDidChange(with _: DatabaseEvent) {}

    func databaseDidCommit(_: Database) {
        onCommit(commits.withLock { commits in
            commits += 1
            return commits
        })
    }

    func databaseDidRollback(_: Database) {}
}
