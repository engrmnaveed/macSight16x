// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

@Suite(.timeLimit(.minutes(10)))
struct FlowStoreLateSignatureTests {
    private static let list = Made.unrelated.union(PipelineProgram.browsers)

    /// Give the store the connection and its end before the clock moves on to the next signature check.
    private static func connect(_ number: Int, _ program: PipelineProgram, on bench: inout StoreBench) async
        -> PipelineFlow
    {
        bench.programs[program.key] = program
        let flow = PipelineFlow(number, program, at: bench.now, host: PipelineFlow.browsersHost)
        await bench.appear(flow)
        await bench.pass(1)
        bench.send(.ended(flow.record(end: bench.now)), of: flow)
        await bench.commit()
        return flow
    }

    private static func started() async throws -> (FlowsDatabase, StoreBench) {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(
            store, [], sources: [.sampling, .contentFilter(watchOnly: true)], browsers: Made.unrelated
        )
        await bench.subscribe()
        return (flows, bench)
    }

    @Test(arguments: [0.0, 3, 11], [false, true])
    func `the list finds the copy whether it was read before, between or after the two connections`(
        signedAt: Double, restarted: Bool
    ) async throws {
        var (flows, bench) = try await Self.started()
        defer { withExtendedLifetime(flows) {} }
        let copy = PipelineProgram.renamed(20, signedAt: signedAt)
        let first = await Self.connect(1, copy, on: &bench)
        #expect(try await bench.record(first).attribution.process?.signing.isKnown == (signedAt == 0))
        await bench.pass(6)
        await bench.commit()
        #expect(try await bench.record(first).attribution.process?.signing.isKnown == (signedAt < 7))
        let second = await Self.connect(2, copy, on: &bench)
        await bench.pass(6)
        _ = await bench.quit()
        #expect(try await bench.record(second).attribution.process?.signing.isKnown == true)
        try await bench.store.runJobs(at: Made.time(180))
        try await FlowStartGateTests.checkTables(bench.store, places: 2)
        let store = restarted ? FlowStore(database: bench.store.database, clock: HandClock()) : bench.store
        try await store.scrubFarEnds(of: Self.list)
        try await FlowStartGateTests.checkTables(store, places: 0)
        #expect(try await store.changes(after: 0, limit: 10).records.count == 2)
    }

    @Test(arguments: [false, true])
    func `after exec the first signature stands and the copy loses only its own place`(samePath: Bool) async throws {
        var (flows, bench) = try await Self.started()
        defer { withExtendedLifetime(flows) {} }
        let copy = PipelineProgram.renamed(20, signedAt: 5)
        let tool = PipelineProgram(pid: copy.pid, path: samePath ? copy.path : "/opt/example/bin/tool")
        let first = await Self.connect(1, tool, on: &bench)
        let original = try await bench.record(first).attribution.process?.signing
        let second = await Self.connect(2, copy, on: &bench)
        #expect(try await bench.record(second).facts.isFarEndNotKept == !samePath)
        try await bench.store.runJobs(at: Made.time(180))
        await bench.pass(6)
        _ = await bench.quit()
        #expect(try await bench.record(first).attribution.process?.signing == original)
        #expect(try await !bench.record(first).facts.isFarEndNotKept)
        #expect(try await bench.record(second).facts.isFarEndNotKept)
        #expect(bench.store.farEndsLeftOut == 1)
        try await bench.store.scrubFarEnds(of: Self.list)
        try await FlowStartGateTests.checkTables(bench.store, places: 1)
    }

    static func storedCopy() async throws -> (FlowStore, PipelineStage) {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows, browsers: Made.unrelated)
        try await stage.start()
        let copy = PipelineProgram.renamed(20)
        stage.set(copy)
        let flow = PipelineFlow(1, copy, host: PipelineFlow.browsersHost)
        stage.send(.appeared(flow.record()))
        try await stage.pass(2, until: "The first record waits") {
            await stage.pipeline.core.open[flow.id] != nil
        }
        stage.send(.ended(flow.record(end: stage.now)))
        try await stage.pass(2, until: "The end waits") {
            await stage.pipeline.core.ended.count == 1
        }
        await stage.pipeline.commitNow()?.value
        try await store.runJobs(at: Made.time(180))
        try await FlowStartGateTests.checkTables(store, places: 1)
        return (store, stage)
    }

    @Test(arguments: [false, true])
    func `the signature comes during a hold, with and without a stop`(stop: Bool) async throws {
        let (store, stage) = try await Self.storedCopy()
        let ticket = store.holdWriting()
        stage.set(.renamed(20, signedAt: 0))
        try await stage.pass(8, until: "The answer waits for the next write") {
            await stage.pipeline.core.queue.items.contains(where: \.isSignature)
        }
        await stage.pipeline.commitNow()?.value
        #expect(await stage.pipeline.core.isBatchHeld)
        try await FlowStartGateTests.checkTables(store, places: 1)
        if stop {
            _ = try await stage.stop()
            let next = FlowStore(database: stage.flows.database)
            try await next.scrubFarEnds(of: Self.list)
            try await FlowStartGateTests.checkTables(next, places: 0)
        } else {
            await stage.pipeline.change(to: Self.list, agents: .none, during: ticket) {}
            await stage.pipeline.commitNow()?.value
            try #require(await stage.pipeline.goOnWriting(after: ticket))
            await stage.pipeline.commitNow()?.value
            try await FlowStartGateTests.checkTables(store, places: 0)
            _ = try await stage.stop()
        }
    }

    @Test func `a late signature alone never makes a process, even after erasing a real one`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow(1, MadeProgram.copyUnread.forSystem(5001, joinFlags: .provisional))
        let word = try FlowSignature(process: MadeProgram.copy.process(5001), connection: flow.id)
        let batch = FlowBatch(signatures: [word])
        try await fixture.store.write(batch)
        #expect(try await fixture.rows("SELECT id FROM process").isEmpty)
        try await fixture.write(flow.opened(fixture.looks))
        #expect(try await fixture.rows("SELECT id FROM process").count == 1)
        try await fixture.store.eraseActivity(at: Made.time(30))
        try await fixture.store.write(batch)
        #expect(try await fixture.rows("SELECT id FROM process").isEmpty)
        try await FlowStartGateTests.checkTables(fixture.store, places: 0)
    }

    @Test func `a connection that names neither a session nor a process has no place`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow(1, Made.app(process: nil))
        try await fixture.write(flow.opened(fixture.looks))
        #expect(try await fixture.record(flow).facts.isFarEndNotKept)
        #expect(fixture.store.farEndsLeftOut == 1)
        try await FlowStartGateTests.checkTables(fixture.store, places: 0)
    }

    @Test(arguments: ["platform", "ad_hoc", "validity"], [false, true])
    func `a NULL mark hides no browser and does not block the clearing`(mark: String, root: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let copy = try MadeProgram.copy.process(5001)
        let attribution = try root
            ? Made.agent(program: Made.program(signing: copy.signing), process: Made.process(5002))
            : MadeProgram.copy.forSystem(5001)
        try await fixture.write(MadeFlow(1, attribution).opened(fixture.looks))
        try await fixture.store.runJobs(at: Made.time(180))
        try await FlowStartGateTests.checkTables(fixture.store, places: 1)
        let column = root ? "session SET root_" : "process SET "
        try await fixture.damage("UPDATE \(column)\(mark) = NULL")
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        try await FlowStartGateTests.checkTables(fixture.store, places: 0)
        #expect(fixture.store.givesFarEnds)
    }
}
