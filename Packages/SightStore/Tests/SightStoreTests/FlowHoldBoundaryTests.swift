// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

@Suite(.timeLimit(.minutes(25)))
struct FlowHoldBoundaryTests {
    @Test func `a hold hides a browser destination already in the recent list`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows)
        try await stage.start()
        let browser = PipelineProgram.browser(20)
        stage.set(browser)
        let flow = PipelineFlow(1, browser, host: PipelineFlow.browsersHost)
        stage.send(.appeared(flow.record()))
        try await stage.pass(5, until: "This opening belongs to the browser") {
            await stage.pipeline.core.tail.farEnd(of: flow.id) != nil
        }
        let recent = try #require(await stage.pipeline.recentFarEnd(of: flow.id))
        #expect(recent.remote == .known(flow.remote))
        let change = store.holdWriting()
        #expect(await stage.pipeline.recentFarEnd(of: flow.id) == nil)
        await stage.pipeline.change(to: PipelineProgram.browsers, agents: .none, during: change) {}
        await stage.pipeline.commitNow()?.value
        #expect(await stage.pipeline.goOnWriting(after: change))
        #expect(await stage.pipeline.recentFarEnd(of: flow.id) == recent)
        _ = try await stage.stop()
    }

    @Test func `a stop starts its gap at the last committed reading`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows)
        try await stage.start()
        stage.set(.app(21))
        stage.clock.advance(by: .seconds(10))
        let opening = PipelineFlow(1, .app(21), at: 10, host: "one.example")
        stage.send(.appeared(opening.record()))
        try await stage.pass(1, until: "The first opening can be committed") {
            await stage.pipeline.core.queue.items.count == 1
        }
        await stage.pipeline.commitNow()?.value
        let run = try #require(await store.unfinishedRuns().first)
        #expect(run.progress.readThrough == Made.time(10))
        stage.clock.advance(by: .seconds(3))
        _ = store.holdWriting()
        stage.send(.updated(opening.record(lastSeen: stage.now)))
        try await stage.pass(1, until: "The later reading waits") {
            await stage.pipeline.core.queue.items.count == 1
        }
        stage.clock.advance(by: .seconds(7))
        _ = try await stage.stop()
        let gaps = try await store.observation(over: Made.time(0) ..< Made.time(30)).gaps
        #expect(gaps.map(\.reason) == [.known(.fellBehind)])
        #expect(gaps.first?.from == run.progress.readThrough)
        #expect(gaps.first?.to == Made.time(stage.now))
    }

    @Test func `a restart after a kill covers two unfinished runs once`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        try await store.scrubFarEnds(of: Made.unrelated)
        let run = FlowStoreFixture.exactRun
        let id = try await store.openRun(run)
        let saved = try FlowRunProgress(run: id, of: run, readThrough: Made.time(8), latestLook: nil, ended: nil)
        try await store.write(FlowBatch(runs: [saved]))
        _ = store.holdWriting()
        let held = PipelineStage(over: store, in: flows, start: .seconds(23))
        try await held.start()
        await held.pipeline.commitNow()?.value
        #expect(try await store.unfinishedRuns().map(\.progress.readThrough) == [Made.time(8), Made.time(23)])

        // Take the file before stop can write any loss or the missing end of the first run.
        let file = flows.database.url
        let folder = try TemporaryFolder()
        let copy = try CrashTests.copy(file, walLength: CrashTests.walSize(file), to: folder, name: "held.sqlite")
        _ = try await held.stop()
        let database = try await SightDatabase.open(at: copy)
        defer { database.close() }
        let next = FlowStore(database: database)
        let restarted = PipelineStage(over: next, in: flows, start: .seconds(41))
        try await restarted.start()
        _ = try await restarted.stop()
        let gaps = try await next.observation(over: Made.time(0) ..< Made.time(45)).gaps
        #expect(gaps.map(\.reason) == [.known(.notRunning)])
        #expect(gaps.map(\.from) == [Made.time(8)])
        #expect(gaps.map(\.to) == [Made.time(41)])
    }

    @Test func `clearing both lists cannot release a hold inside recognition`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows, browsers: Made.unrelated)
        try await stage.start()
        let change = store.holdWriting()
        let list = PipelineProgram.browsers
        await stage.pipeline.change(to: list, agents: .none, during: change) {
            // Wait for the interim clearing to finish while recognition has yet to return.
            await stage.pipeline.commitNow()?.value
            let interim = store.database.farEnds.withLock { $0.memory.browsers }
            #expect(interim == Made.unrelated.union(list))
            #expect(await !stage.pipeline.goOnWriting(after: change))
            #expect(!store.givesFarEnds)
        }
        await stage.pipeline.commitNow()?.value
        #expect(await stage.pipeline.goOnWriting(after: change))
        _ = try await stage.stop()
    }

    @Test func `a hold beginning at transaction entry prevents the batch`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let store = fixture.store
        // SQLite starts the transaction after submit's early check and before the writer takes its memory.
        try await fixture.flows.pool.whenWriterBegins("BEGIN") {
            _ = store.holdWriting()
        }
        let batch = try FlowBatch(changes: [MadeFlow().opened(fixture.looks)])
        #expect(try await !store.submit(batch))
        #expect(store.hold != nil)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
    }

    @Test func `a later store list invalidates the pipeline clearance`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows)
        try await stage.start()
        let change = store.holdWriting()
        await stage.pipeline.change(to: Made.unrelated, agents: .none, during: change) {}
        await stage.pipeline.commitNow()?.value
        try #require(await stage.pipeline.clearance?.hold === change)
        try await store.scrubFarEnds(of: PipelineProgram.browsers)
        #expect(await !stage.pipeline.goOnWriting(after: change))
        #expect(store.hold === change)
        _ = try await stage.stop()
    }
}
