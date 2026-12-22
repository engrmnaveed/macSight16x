// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// How often the age of the contact history is counted (store.md §15.7).
struct ContactHistoryTests {
    /// How many times the store looked through the coverage and its gaps.
    private final class Counts: Sendable {
        private let taken = Mutex(0)

        func add() {
            taken.withLock { $0 += 1 }
        }

        /// The number since the last time it was asked.
        func since() -> Int {
            taken.withLock { count in
                defer { count = 0 }
                return count
            }
        }
    }

    // MARK: - The rule

    @Test func `a short history is counted again only once the minutes it lacked were written`() {
        var history = ContactHistory()
        var counted = 0
        func isOldEnough(_ minutes: Int) -> Bool {
            history.isOldEnough { limit in
                counted += 1
                return min(minutes, limit)
            }
        }
        #expect(!isOldEnough(1000))
        #expect(!isOldEnough(1440), "440 minutes are lacking, and none was written since")
        history.observed(minutes: 439)
        #expect(!isOldEnough(1440))
        #expect(counted == 1)
        history.observed(minutes: 1)
        #expect(!isOldEnough(1430), "a gap was written over ten of the minutes")
        #expect(counted == 2)
        history.observed(minutes: 0)
        #expect(!isOldEnough(1440))
        history.observed(minutes: 60)
        #expect(isOldEnough(1440))
        #expect(counted == 3)
    }

    @Test func `a history old enough stays so, and one that begins earlier is counted again`() {
        var history = ContactHistory()
        #expect(!history.isOldEnough { _ in 0 })
        history.beginsEarlier()
        #expect(history.isOldEnough { $0 })
        history.beginsEarlier()
        history.observed(minutes: 5)
        #expect(history.isOldEnough { _ in 0 }, "it is not counted again")
    }

    // MARK: - In the store

    @Test func `the history is counted once for a batch, and not again before it can have grown enough`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let counts = Counts()
        try await fixture.flows.pool.write { connection in
            connection.trace { event in
                if case let .statement(statement) = event, statement.sql == StoreSQL.contactHistoryMinutes {
                    counts.add()
                }
            }
        }
        func open(_ numbers: ClosedRange<UInt8>) async throws -> Int {
            try await fixture.store.write(FlowBatch(changes: numbers.map {
                try MadeFlow.seen($0, at: 5, to: $0).opened(fixture.looks)
            }))
            return counts.since()
        }
        #expect(try await open(1 ... 50) == 1)
        #expect(try await open(51 ... 60) == 0)
        try await fixture.observe(minutes: 0 ..< 1439)
        #expect(try await open(61 ... 70) == 0, "a minute is still lacking")
        try await fixture.observe(minutes: 1439 ..< 1440)
        #expect(try await open(71 ... 80) == 1)
        #expect(try await fixture.record(MadeFlow(80)).firstContact.forActor == .known(true))
        try await fixture.observe(minutes: 1440 ..< 1500)
        #expect(try await open(81 ... 90) == 0, "a history old enough stays so")
    }

    @Test func `a run that began earlier has the history counted again`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow(1).opened(fixture.looks))
        #expect(try await fixture.record(MadeFlow(1)).firstContact.forActor == .unknown(.notReported))
        // Its minutes are before the first run's, so they count only from the moment it was opened.
        try await fixture.ageContactHistory()
        try await fixture.write(MadeFlow.seen(2, at: 6, to: 9).opened(fixture.looks))
        #expect(try await fixture.record(MadeFlow(2)).firstContact.forActor == .known(true))
    }

    /// A batch that is refused is written again later, or never, so what it held counts for nothing.
    @Test func `the minutes of a refused batch are not counted as written`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let counts = Counts()
        try await fixture.write(MadeFlow(1).opened(fixture.looks))
        try await fixture.flows.pool.write { connection in
            connection.trace { event in
                if case let .statement(statement) = event, statement.sql == StoreSQL.contactHistoryMinutes {
                    counts.add()
                }
            }
        }
        let none = try CountReading(latest: .known(0), maximum: 0)
        let minutes = try (0 ..< 1440).map {
            try CoverageReading(
                run: fixture.looks,
                minute: Made.minute + $0 * 60,
                interval: .seconds(5),
                state: .looking,
                unreadable: none,
                overLimit: none,
                processesOverLimit: .known(0)
            )
        }
        let unknown = try FlowRunProgress(
            run: FlowRunID(rawValue: 99),
            of: FlowStoreFixture.looksRun,
            readThrough: Made.time(1),
            latestLook: nil,
            ended: nil
        )
        await #expect(throws: FlowSinkError.refused) {
            try await fixture.store.write(FlowBatch(runs: [unknown], coverage: minutes))
        }
        try await fixture.write(MadeFlow(2).opened(fixture.looks))
        #expect(counts.since() == 0)
    }
}
