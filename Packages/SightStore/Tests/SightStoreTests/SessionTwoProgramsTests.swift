// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// One session, two programs: a process that runs one copy of an agent's program while Sight runs, and another copy
/// when Sight starts again (store.md §15.7).
struct SessionTwoProgramsTests {
    private static let copy = "/opt/example/bin/helper"
    private static let otherCopy = "/Applications/Example.app/Contents/MacOS/helper"

    /// Why the store must be ready for it. If this fails one day, the rule it is there for can go.
    @Test func `after a restart the engine gives the same session another program`() throws {
        let before = try ToldLife(rootAt: Self.copy)
        let after = try ToldLife(rootAt: Self.otherCopy, now: 60)
        #expect(before.answer?.attribution.session == ToldLife.session)
        #expect(after.answer?.attribution.session == ToldLife.session)
        #expect(before.answer?.rootProgram?.path == .known(ObservedString(Self.copy)))
        #expect(after.answer?.rootProgram?.path == .known(ObservedString(Self.otherCopy)))
    }

    /// The pipeline of one life of Sight, over the database that the lives share.
    private static func bench(
        rootAt path: String,
        over flows: FlowsDatabase,
        at now: Double = 0
    ) async throws -> StoreBench {
        var bench = StoreBench(FlowStore(database: flows.database, clock: HandClock()), [], at: now)
        bench.seam = try ToldLife(rootAt: path, now: now).seam
        await bench.subscribe()
        return bench
    }

    /// What the row does not have, a clearing could not find by it: the connection is stored, and where it went is not.
    /// Nothing is refused, since nobody did anything wrong.
    @Test(arguments: [copy, otherCopy])
    func `where another copy connects is left out, and the connection is stored`(second: String) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        var before = try await Self.bench(rootAt: Self.copy, over: flows)
        let old = PipelineFlow(1, of: ToldLife.tool)
        await before.appear(old)
        await before.pass(20)
        #expect(before.store.farEndsLeftOut == 0)
        _ = await before.quit()

        var after = try await Self.bench(rootAt: second, over: flows, at: 60)
        let new = PipelineFlow(2, of: ToldLife.tool, at: 60)
        await after.appear(new)
        await after.pass(20)
        // Its later records say where it goes too, and change nothing of that.
        after.send(.ended(new.record(end: 80)), of: new)
        await after.pass(20)

        let isSameCopy = second == Self.copy
        let records = try await after.records()
        let (first, last) = try (#require(records[old.id]), #require(records[new.id]))
        #expect(first.facts.remote == .known(old.remote))
        #expect(last.facts.remote == (isSameCopy ? .known(new.remote) : .unknown(.notKept)))
        #expect(last.facts.end?.time == Made.time(80))
        #expect(first.sessionID != nil && first.sessionID == last.sessionID)
        #expect(last.attribution.rootProgram?.path == .known(ObservedString(Self.copy)), "the first program stands")
        #expect(after.store.farEndsLeftOut == (isSameCopy ? 0 : 1))
        #expect(before.core.counts.changesRefused == 0)
        #expect(after.core.counts.changesRefused == 0)
    }

    /// The row went with everything else, so the next is made of the program that runs now.
    @Test func `after an erase the session's row has the program that runs then`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        var before = try await Self.bench(rootAt: Self.copy, over: flows)
        await before.appear(PipelineFlow(1, of: ToldLife.tool))
        await before.pass(20)
        _ = await before.quit()

        var after = try await Self.bench(rootAt: Self.otherCopy, over: flows, at: 60)
        let left = PipelineFlow(2, of: ToldLife.tool, at: 60)
        await after.appear(left)
        await after.pass(20)
        #expect(after.store.farEndsLeftOut == 1)
        try await after.store.eraseActivity(at: after.moment.store)
        after.core.erase(at: after.moment)
        let new = PipelineFlow(3, of: ToldLife.tool, at: 80)
        await after.subscribe([left, new])
        await after.pass(20)
        let records = try await after.records()
        #expect(Set(records.keys) == [new.id])
        #expect(records[new.id]?.facts.remote == .known(new.remote))
        #expect(records[new.id]?.attribution.rootProgram?.path == .known(ObservedString(Self.otherCopy)))
        #expect(after.store.farEndsLeftOut == 1)
        #expect(after.core.counts.changesRefused == 0)
    }
}
