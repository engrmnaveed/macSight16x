// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// Reads that go on while something is erased. The rows are deleted in a transaction of their own, before the files are
/// done with, so whatever is read from then on is read from a state that has none (store.md §6).
@Suite(.timeLimit(.minutes(10)))
struct EraseReadTests {
    /// The three erases there are. They share one database.
    enum Erase: CaseIterable {
        case vitals, connections, answers

        /// What it begins once the rows are gone.
        var next: String {
            switch self {
            case .vitals, .connections: StoreSQL.vacuum
            case .answers: "CREATE TEMP TABLE program_answer_copy"
            }
        }

        /// The answers are few, and are written again with no read under way.
        var readsGoOn: Bool {
            self != .answers
        }
    }

    /// One database with some of everything in it.
    private struct Stores {
        let flows: FlowStoreFixture
        let vitals: MetricsStore
        let answers: ProgramAnswerStore

        static func make() async throws -> Stores {
            let flows = try await FlowStoreFixture.make()
            let clock = ManualStoreClock(wall: Made.time(0))
            let database = flows.flows.database
            let answers = ProgramAnswerStore(database: database, build: "1", clock: clock)
            let stores = try Stores(
                flows: flows, vitals: MetricsStore(database: database, clock: clock), answers: #require(answers)
            )
            try await database.pool.write { try MigrationTests.sampleRows["metrics-1"]?.insert($0) }
            try await flows.open([MadeFlow.seen(1, at: 5)])
            try await stores.answers.keep(.agent, for: AnswerFixture.program())
            return stores
        }

        func erase(_ erase: Erase) async throws {
            switch erase {
            case .vitals: #expect(try await vitals.eraseAll() == .erased)
            case .connections: #expect(try await flows.store.eraseActivity(at: Made.time(500)) == .done)
            case .answers: #expect(try await answers.eraseAll() == .done)
            }
        }

        /// How many rows the stores' own reads give of what is erased, and of the two others.
        func read(_ erase: Erase) async throws -> (erased: Int, others: Int) {
            let names = try await flows.flows.pool.read { connection in
                try String.fetchAll(connection, sql: "SELECT name FROM metric_series")
            }
            let rows = try await [
                Erase.vitals: names.count,
                .connections: flows.store.changes(after: 0, limit: 10).records.count,
                .answers: answers.answers().count,
            ]
            let all = rows.values.reduce(0, +)
            return (rows[erase, default: 0], all - rows[erase, default: 0])
        }
    }

    @Test(arguments: Erase.allCases)
    func `a read begun once the rows are deleted finds none, to the end`(erase: Erase) async throws {
        let stores = try await Stores.make()
        let before = try await stores.read(erase)
        #expect(before.erased > 0 && before.others > 1)
        let areGone = AsyncStream<Void>.makeStream()
        let answered = Atomic<Int>(0)
        try await stores.flows.flows.pool.whenWriterBegins(erase.next) {
            areGone.continuation.finish()
            // The files are not touched before three reads have come back.
            let deadline = ContinuousClock.now + .seconds(60)
            while erase.readsGoOn, answered.load(ordering: .relaxed) < 3, ContinuousClock.now < deadline {
                Thread.sleep(forTimeInterval: 0.001)
            }
        }
        let isOver = Atomic<Bool>(false)
        let erasing = Task {
            defer { isOver.store(true, ordering: .relaxed) }
            try await stores.erase(erase)
        }
        for await _ in areGone.stream {}
        var found: [Int] = []
        repeat {
            let rows = try await stores.read(erase)
            found.append(rows.erased)
            #expect(rows.others == before.others)
            answered.add(1, ordering: .relaxed)
        } while !isOver.load(ordering: .relaxed)
        try await erasing.value
        #expect(found.allSatisfy { $0 == 0 }, "\(found)")
        #expect(!erase.readsGoOn || found.count >= 3)
    }
}
