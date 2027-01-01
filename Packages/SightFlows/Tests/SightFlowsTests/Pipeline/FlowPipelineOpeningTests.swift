// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import Testing

/// Waiting for the pipeline to open its runs, which the app does before its first pull (store.md §7). The limit is a
/// ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineOpeningTests {
    private static let app = MadeProcess.app(10)
    private static let flow = MadeFlow(1, app)

    /// What a start that crashed left in the store: a run without an end, and a connection open in it.
    private static func left() async throws -> SinkModel {
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows()[flow.id]?.isOpen == true }
        let left = await rig.sink.model
        await rig.stop()
        return left
    }

    /// A rig that starts a while after that, whose store is still clearing by the list of browsers.
    private static func clearing(after last: SinkModel) async throws -> PipelineRig {
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.sink.begin(after: last)
        await rig.sink.hold()
        rig.clock.advance(by: .seconds(100))
        await rig.pipeline.start()
        try await rig.eventually("The store clears") { await rig.sink.isHolding }
        return rig
    }

    /// Moves the clock on by some seconds, one at a time, each once the waiting call sleeps beside the timer.
    private static func pass(_ seconds: Int, _ rig: PipelineRig) async throws {
        for _ in 0 ..< seconds {
            try await rig.eventually("It waits") { rig.clock.sleepers.count == 2 }
            rig.clock.advance(by: .seconds(1))
        }
    }

    /// No regular commit falls into the seconds that pass here, so the end is there because the wait asked for it.
    @Test func `it lasts until the store has the run and the end of what the last start left`() async throws {
        let rig = try await Self.clearing(after: Self.left())
        let waiting = Task { await rig.pipeline.waitUntilOpen(atMost: .seconds(600)) }
        try await Self.pass(3, rig)
        try await rig.eventually("It still waits") { rig.clock.sleepers.count == 2 }
        #expect(await rig.sink.model.runs.count == 1)

        await rig.sink.release()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        #expect(await rig.rows()[Self.flow.id]?.isOpen == true)
        try await Self.pass(1, rig)
        #expect(await result(of: waiting)?.get() == true)
        let model = await rig.sink.model
        #expect(model.runs.count == 2)
        #expect(model.rows[Self.flow.id]?.isOpen == false)
        #expect(model.progress[FlowRunID(rawValue: 1)]?.ended != nil)
        await rig.stop()
    }

    /// What the last start left goes into the queue as there is room, and the run is opened before the rest of it.
    @Test func `with more left open than the queue holds, it is not open before the last end is in the queue`() {
        var bench = CoreBench(limits: FlowLimits(held: 50, queue: 100, batch: 20))
        bench.add(Self.app)
        let flows = (1 ... 300).map { MadeFlow($0, Self.app) }
        bench.subscribe(.sampling, flows.map { $0.record() })
        bench.pass(60)
        #expect(flows.allSatisfy { bench.row($0)?.isOpen == true })

        bench.crash()
        bench.tick()
        bench.begin()
        bench.send(.lookedAt(CoreBench.streamTime(bench.now)))
        bench.send(.resynchronized)
        #expect(!bench.core.isOpen, "the store does not know the run")
        var batches = 0
        while let step = bench.core.nextStep(at: bench.moment) {
            if case .write = step {
                batches += 1
                #expect(bench.core.isOpen == bench.core.effects.isEmpty)
                #expect(batches > 1 || !bench.core.isOpen, "most of the ends are not in the queue")
            }
            bench.core.finish(step, bench.sink.take(step), at: bench.moment)
        }
        #expect(bench.core.isOpen)
        bench.commit()
        #expect(flows.allSatisfy { bench.row($0)?.isOpen == false })
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `it ends at its limit while the store still clears`() async throws {
        let rig = try await Self.clearing(after: SinkModel())
        let waiting = Task { await rig.pipeline.waitUntilOpen(atMost: .seconds(4.5)) }
        try await Self.pass(5, rig)
        #expect(await result(of: waiting)?.get() == false)
        await rig.sink.release()
        await rig.stop()
    }

    @Test func `it ends when its caller is cancelled`() async throws {
        let rig = try await Self.clearing(after: SinkModel())
        let waiting = Task { await rig.pipeline.waitUntilOpen(atMost: .seconds(600)) }
        try await rig.eventually("It waits") { rig.clock.sleepers.count == 2 }
        waiting.cancel()
        #expect(await result(of: waiting)?.get() == false)
        await rig.sink.release()
        await rig.stop()
    }

    @Test func `before the start it does not wait`() async {
        let rig = PipelineRig(Self.app)
        #expect(await !rig.pipeline.waitUntilOpen(atMost: .seconds(600)))
        #expect(rig.clock.sleepers.isEmpty)
    }

    /// Nothing of a run that the store refused is ever stored, so there is nothing to wait for.
    @Test func `a run that the store refuses is not waited for`() async throws {
        let rig = PipelineRig(Self.app)
        await rig.sink.fail([nil, nil, .refused])
        await rig.pipeline.start()
        try await rig.eventually("Its run is refused") { await rig.pipeline.core.isGivenUp(.sampling) }
        #expect(await !rig.pipeline.waitUntilOpen(atMost: .seconds(600)))
        await rig.stop()
    }
}
