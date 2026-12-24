// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// What an erase of the vitals leaves in the database's files: nothing once it says that it is done (store.md §6).
@Suite(.timeLimit(.minutes(10)))
struct EraseFilesTests {
    /// A name and a reading that stand nowhere else in a database, so its bytes can be searched for them.
    private static let name = "only-among-these-vitals"
    private static let reading = 8123.456789012345

    /// Two hours of twenty metrics.
    private static func stored() async throws -> (fixture: StoreFixture, provider: GeneratedProvider) {
        let fixture = try await StoreFixture()
        let metrics = (0 ..< 20).map { number in
            MetricID("generated.share", instance: .named(ObservedString("\(name)-\(number)")))
        }
        let provider = GeneratedProvider(clock: fixture.clock, metrics: metrics) { _, _ in .known(reading) }
        try await fixture.simulate(provider, for: 7200)
        #expect(try await fixture.count("metric_series") == 20)
        #expect(try copies(at: fixture.databaseURL) > 20)
        return (fixture, provider)
    }

    private static func copies(at url: URL) throws -> Int {
        let stored = withUnsafeBytes(of: reading.bitPattern.bigEndian) { Data($0) }
        return try DatabaseFiles.copies(of: [Data(name.utf8), stored], at: url)
    }

    // MARK: - Reads meanwhile

    /// The old rows stay in the files for as long as someone reads them, and the erase does not say that it is done.
    @Test func `with a read under way it is done only once that is over`() async throws {
        let (fixture, _) = try await Self.stored()
        let (store, database) = (fixture.store, fixture.store.database)
        let (isReading, mayEnd) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let isOver = Mutex(false)
        let reading = Task {
            try await database.pool.read { connection in
                let count = "SELECT count(*) FROM metric_series"
                let before = try Int.fetchOne(connection, sql: count)
                isReading.continuation.finish()
                mayEnd.wait()
                isOver.withLock { $0 = true }
                return try [before, Int.fetchOne(connection, sql: count)]
            }
        }
        defer { mayEnd.signal() }
        for await _ in isReading.stream {}
        let hasBegun = Mutex(false)
        try await database.pool.whenWriterBegins(StoreSQL.vacuum) { hasBegun.withLock { $0 = true } }
        let erasing = Task {
            let result = try await store.eraseAll()
            return (result, isOver.withLock(\.self))
        }
        let deadline = ContinuousClock.now + .seconds(60)
        while !hasBegun.withLock(\.self), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        let isRebuilding = hasBegun.withLock(\.self)
        #expect(isRebuilding, "the file is rebuilt while the read goes on")
        #expect(try Self.copies(at: fixture.databaseURL) > 0)
        mayEnd.signal()
        let (result, wasOver) = try await erasing.value
        #expect(result == .erased && wasOver)
        #expect(try await reading.value == [20, 20], "it read the state it began with")
        #expect(try Self.copies(at: fixture.databaseURL) == 0)
    }
}
