// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import SightVitals
import Testing

/// What a quit does with the rebuild of the files that the erase of the vitals begins, and with one that is whole when
/// the quit comes (store.md §6, §15.8).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct QuitCompactionTests {
    /// A name that stands nowhere else in a database, so its bytes can be searched for it.
    private static let name = "only-among-these-vitals"

    /// An hour of ten metrics, and the flow store over the same database, which is the one that a quit tells.
    private static func stored() async throws -> (fixture: StoreFixture, flows: FlowStore) {
        let fixture = try await StoreFixture()
        let metrics = (0 ..< 10).map { number in
            MetricID("generated.share", instance: .named(ObservedString("\(name)-\(number)")))
        }
        let provider = GeneratedProvider(clock: fixture.clock, metrics: metrics) { _, _ in .known(5) }
        try await fixture.simulate(provider, for: 3600)
        #expect(try copies(in: fixture) > 0)
        let flows = FlowStore(database: fixture.store.database, clock: HandClock())
        try await flows.scrubFarEnds(of: Made.unrelated)
        return (fixture, flows)
    }

    private static func copies(in fixture: StoreFixture) throws -> Int {
        try DatabaseFiles.copies(of: [Data(name.utf8)], at: fixture.databaseURL)
    }

    private static func mark(_ database: SightDatabase) async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }

    /// Closes the database, opens it as the next start does, and says what that did about what was owed.
    private static func nextStart(_ fixture: StoreFixture) async throws -> FlowCompaction {
        await fixture.store.close()
        let database = try await SightDatabase.open(at: fixture.databaseURL)
        defer { database.close() }
        return database.compactionAtStart
    }

    // MARK: - The erase of the vitals

    /// The rows are gone, and the mark has the next start clear the files.
    @Test func `a quit gives up the rebuild that an erase of the vitals waits for`() async throws {
        let (fixture, flows) = try await Self.stored()
        let hold = Hold()
        async let erased = fixture.store.eraseAll(by: hold.rebuild)
        #expect(await eventually { hold.isInside })
        await flows.prepareToQuit(rebuilding: false)
        #expect(try await erased == .oldPagesMayRemain)
        #expect(hold.begun == 1)
        #expect(try await fixture.count("metric_series") == 0)
        #expect(try await Self.mark(fixture.store.database) == .cleared)
        #expect(try Self.copies(in: fixture) > 0)

        #expect(try await Self.nextStart(fixture) == .done)
        #expect(try Self.copies(in: fixture) == 0)
    }

    @Test func `an erase of the vitals during a quit leaves the files to the next start`() async throws {
        let (fixture, flows) = try await Self.stored()
        let rebuilds = Rebuilds()
        await flows.prepareToQuit(rebuilding: false)
        #expect(try await fixture.store.eraseAll(by: rebuilds.run) == .oldPagesMayRemain)
        #expect(rebuilds.runs == 0)
        #expect(try await fixture.count("metric_series") == 0)
        #expect(try await Self.mark(fixture.store.database) == .cleared)
        #expect(try await Self.nextStart(fixture) == .done)
        #expect(try Self.copies(in: fixture) == 0)
    }

    /// As when Sight is removed and its record kept: no start may follow.
    @Test func `a quit that asks for the rebuild lets the one of an erase of the vitals go on`() async throws {
        let (fixture, flows) = try await Self.stored()
        let hold = Hold()
        async let erased = fixture.store.eraseAll(by: hold.rebuild)
        #expect(await eventually { hold.isInside })
        await flows.prepareToQuit(rebuilding: true)
        hold.letGo()
        #expect(try await erased == .erased)
        #expect(try await Self.mark(fixture.store.database) == nil)
        #expect(try Self.copies(in: fixture) == 0)
    }

    // MARK: - A rebuild that is whole

    /// Only the log is left to empty then, which takes a moment. The next start would do all of it again.
    @Test func `a file that is already rebuilt when the quit comes is kept`() async throws {
        let (fixture, flows) = try await Self.stored()
        let hold = Hold()
        async let erased = fixture.store.eraseAll { connection in
            try SightDatabase.rebuild(connection)
            // A quit ends the wait, as it ends every statement.
            try? hold.wait(connection)
        }
        #expect(await eventually { hold.isInside })
        await flows.prepareToQuit(rebuilding: false)
        #expect(try await erased == .erased)
        #expect(try await Self.mark(fixture.store.database) == nil)
        #expect(try Self.copies(in: fixture) == 0)
        #expect(try await Self.nextStart(fixture) == .notOwed)
    }
}
