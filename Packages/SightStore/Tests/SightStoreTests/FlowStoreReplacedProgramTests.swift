// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// One process, two programs: it connects as one, runs another in its own place (`exec`), and connects again. The
/// store has one row for it, with the first (store.md §15.7 and §15.8).
struct FlowStoreReplacedProgramTests {
    /// The list grows only after both connected, and the process's row says nothing of the second program.
    @Test(arguments: [MadeProgram.helper, .copy])
    func `nothing says where a process connected as a program that joins the list later`(
        browsers: MadeProgram
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let before = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.tool.forSystem(5001))
        let after = try MadeFlow.seen(2, at: 9, to: 2, browsers.forSystem(5001))
        try await fixture.write(before.opened(fixture.looks))
        try await fixture.write(after.opened(fixture.looks))
        try await fixture.runDay(at: 60)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)

        #expect(try await fixture.record(before).facts.remote == before.remote, "the first program is no browser's")
        #expect(try await fixture.record(after).facts == after.facts().farEndNotKept())
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [["01CB007101"]])
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["1"]])
    }

    /// Two words about one process, and whether the second connection keeps its far end while no list names either.
    struct Pair: CustomTestStringConvertible, Sendable {
        let first, second: MadeProgram
        let isKept: Bool

        var testDescription: String {
            "\(first), then \(second)"
        }
    }

    private static let pairs = [
        Pair(first: .tool, second: .tool, isKept: true),
        // The same program, its signature read since, or not read again after Sight was off.
        Pair(first: .toolUnread, second: .tool, isKept: true),
        Pair(first: .tool, second: .toolUnread, isKept: true),
        // Another program, at another place or at the same one.
        Pair(first: .tool, second: .copy, isKept: false),
        Pair(first: .toolUnread, second: .copyUnread, isKept: false),
        Pair(first: .toolUnread, second: .copy, isKept: false),
        Pair(first: .successor, second: .copy, isKept: false),
    ]

    /// By a first record, and by a revision of one that was stored for the first program.
    @Test(arguments: pairs, [false, true])
    func `only the program on the process's row keeps where it connects`(pair: Pair, isRevised: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let given = try pair.first.forSystem(5001, joinFlags: .provisional)
        let first = try MadeFlow.seen(1, at: 5, to: 1, pair.first.forSystem(5001))
        let second = try MadeFlow.seen(2, at: 9, to: 2, isRevised ? given : pair.second.forSystem(5001))
        try await fixture.write(first.opened(fixture.looks), second.opened(fixture.looks))
        if isRevised {
            #expect(try await fixture.record(second).facts.remote == second.remote)
            try await fixture.write(second.revised(pair.second.forSystem(5001, joinFlags: .revised)))
        }
        #expect(try await fixture.record(first).facts.remote == first.remote)
        #expect(try await fixture.record(second).facts.isFarEndNotKept == !pair.isKept)
        #expect(fixture.store.farEndsLeftOut == (pair.isKept ? 0 : 1))
        // A later record still says where it goes, and that is left out without a refusal.
        try await fixture.write(second.updated())
        #expect(try await fixture.record(second).facts.isFarEndNotKept == !pair.isKept)
    }

    /// The signature of the second would else stand beside the path of the first. A row whose own program nobody read
    /// goes with one that was read at its path, and one that says it was somebody else's does not.
    @Test func `the row never says who signed another program than its own`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let unread = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001))
        let replaced = try MadeFlow.seen(2, at: 9, to: 2, MadeProgram.tool.forSystem(5001))
        let read = try MadeFlow.seen(3, at: 12, to: 3, MadeProgram.copy.forSystem(5002))
        try await fixture.write(
            unread.opened(fixture.looks), replaced.opened(fixture.looks), read.opened(fixture.looks)
        )
        #expect(try await fixture.record(unread).attribution.process?.signing == .unknown(.notReported))
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true, true])
    }

    /// What is done in an agent's session is the agent's, whatever program does it.
    @Test func `in a session a second program keeps where it connects`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flows = try [MadeProgram.tool, .helper].enumerated().map { index, program in
            try MadeFlow(UInt8(index + 1), Made.agent(process: program.process(5001)))
        }
        try await fixture.open(flows)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [false, false])
        #expect(fixture.store.farEndsLeftOut == 0)
    }

    // MARK: - A row that cannot be read whole

    /// It vouches for no program and learns nothing, and another program's connection in the same batch is stored as
    /// ever. A flag that is not there at all must not make the write fail, or it would be tried again for good.
    @Test(arguments: [
        "validity = 9", "platform = 2", "path_truncated = 2", "platform = NULL", "ad_hoc = NULL", "validity = NULL",
        "signing_none = 2", "signing_none = 1",
    ], [MadeProgram.tool, .toolUnread])
    func `a damaged row keeps no far end, and stops no other program's`(
        damage: String,
        next: MadeProgram
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow.seen(1, at: 5, to: 1, MadeProgram.tool.forSystem(5001)).opened(fixture.looks))
        try await fixture.damage("UPDATE process SET \(damage)")
        let row = "SELECT * FROM process WHERE pid = 5001"
        let before = try await fixture.rows(row)
        try await fixture.write(
            MadeFlow.seen(2, at: 9, to: 2, next.forSystem(5001)).opened(fixture.looks),
            MadeFlow.seen(3, at: 9, to: 3, next.forSystem(5002)).opened(fixture.looks)
        )
        #expect(try await fixture.rows("""
        SELECT process.pid, flow.destination = 1 FROM flow JOIN process ON process.id = flow.process ORDER BY flow.id
        """) == [["5001", "0"], ["5001", "1"], ["5002", "0"]])
        #expect(fixture.store.farEndsLeftOut == 1)
        #expect(try await fixture.rows(row) == before, "nothing is written over it")
    }

    /// The first program is a browser's that nobody read: by its file's name, or by another process at its path. The
    /// second is no browser's, and its signature beside the first's path would hide the first from a clearing, which
    /// goes by a signature where the path's mark is damaged (store.md §15.8).
    @Test(arguments: [MadeProgram.namesake, .copyUnread], ["path_truncated = 0", "path_truncated = 2"])
    func `a damaged path learns no other program's signature, and its browser is cleared`(
        browsers: MadeProgram,
        damage: String
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let first = try MadeFlow.seen(1, at: 5, to: 1, browsers.forSystem(5001))
        let read = try MadeFlow.seen(2, at: 6, to: 2, MadeProgram.copy.forSystem(5002))
        try await fixture.write(first.opened(fixture.looks), read.opened(fixture.looks))
        try await fixture.damage("UPDATE process SET \(damage) WHERE pid = 5001")
        let second = try MadeFlow.seen(3, at: 9, to: 3, MadeProgram.tool.forSystem(5001))
        try await fixture.write(second.opened(fixture.looks))
        #expect(try await fixture.rows("SELECT signing_id FROM process WHERE pid = 5001") == [["NULL"]])
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [])
    }

    // MARK: - From the pipeline

    /// The pipeline asks its own list about the second program, which names nobody yet, and hands over its far end.
    @Test func `the pipeline goes on where the store leaves a far end out`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        let first = PipelineProgram(pid: 20, path: "/opt/example/bin/fetch")
        var bench = StoreBench(store, [first], browsers: BrowserList(bundlePaths: [], signatures: []))
        await bench.subscribe()
        let before = PipelineFlow(1, first)
        await bench.appear(before)
        await bench.pass(20)
        bench.programs[first.key] = .renamed(20, signedAt: 0)
        let after = PipelineFlow(2, first, at: 20)
        await bench.appear(after)
        await bench.pass(20)
        bench.send(.ended(after.record(end: 40)), of: after)
        await bench.pass(20)

        try await store.scrubFarEnds(of: PipelineProgram.browsers)
        let records = try await bench.records()
        #expect(records[before.id]?.facts.remote == .known(before.remote))
        #expect(records[after.id]?.facts.remote == .unknown(.notKept))
        #expect(records[after.id]?.facts.end?.time == Made.time(40))
        #expect(store.farEndsLeftOut == 1)
        #expect(bench.core.counts.changesRefused == 0)
    }
}
