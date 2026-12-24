// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import Testing

/// Writing what waits when the app asks for it, right before its pages read the store (store.md §15.9). The limit is a
/// ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineWriteTests {
    private static let app = MadeProcess.app(10)

    /// A rig whose pipeline reads its provider live, with connections that are already stored.
    private static func started(storing flows: [MadeFlow] = []) async throws -> PipelineRig {
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        for flow in flows {
            rig.provider.send(.appeared(flow.record()))
        }
        rig.provider.send(.lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "They are stored") { await rig.rows().count == flows.count }
        return rig
    }

    /// Has what waits written, as the app does. A test that is cancelled goes on without it.
    private static func write(_ rig: PipelineRig) async {
        _ = await result(of: Task { await rig.pipeline.writeWhatWaits(atMost: .seconds(600)) })
    }

    /// How many batches the store was given.
    private static func writes(_ rig: PipelineRig) async -> Int {
        await rig.sink.model.steps.count { $0 == "write" }
    }

    /// Whether the store has a connection as over.
    private static func isEnded(_ flow: MadeFlow, in rig: PipelineRig) async -> Bool {
        await rig.rows()[flow.id]?.isOpen == false
    }

    @Test func `what waits is in the store when the call comes back, with no time passing`() async throws {
        let flow = MadeFlow(1, Self.app)
        let rig = try await Self.started(storing: [flow])
        rig.provider.send(.ended(flow.record(end: rig.clock.seconds)))
        try await rig.eventually("Its end is read") { rig.provider.isRead }
        #expect(await !Self.isEnded(flow, in: rig))
        await Self.write(rig)
        #expect(await Self.isEnded(flow, in: rig))
        await rig.stop()
    }

    /// The batch under way has the first one's end, and not the second's.
    @Test func `what came while a batch was written is written too`() async throws {
        let flows = [MadeFlow(1, Self.app), MadeFlow(2, Self.app)]
        let rig = try await Self.started(storing: flows)
        await rig.sink.hold()
        rig.provider.send(.ended(flows[0].record(end: rig.clock.seconds)))
        try await rig.pass(16, until: "The first one's end is being written") { await rig.sink.inside == 1 }
        rig.provider.send(.ended(flows[1].record(end: rig.clock.seconds)))
        try await rig.eventually("The second one's is read") { rig.provider.isRead }
        let writing = Task { await rig.pipeline.writeWhatWaits(atMost: .seconds(600)) }
        try await rig.eventually("It is asked for") { await rig.pipeline.core.isCommitAsked }
        await rig.sink.release()
        #expect(await result(of: writing)?.get() == true)
        for flow in flows {
            #expect(await Self.isEnded(flow, in: rig))
        }
        #expect(await rig.pipeline.core.queue.items.isEmpty)
        await rig.stop()
    }

    /// A page reads what there is, and what failed is tried again when it would have been.
    @Test func `it comes back when the store did not take it, and does not try again`() async throws {
        let flow = MadeFlow(1, Self.app)
        let rig = try await Self.started(storing: [flow])
        rig.provider.send(.ended(flow.record(end: rig.clock.seconds)))
        try await rig.eventually("Its end is read") { rig.provider.isRead }
        await rig.sink.fail([.writeFailed])
        await Self.write(rig)
        #expect(await rig.pipeline.counts.writesFailed == 1)
        await Self.write(rig)
        #expect(await rig.pipeline.counts.writesFailed == 1)
        #expect(await !Self.isEnded(flow, in: rig))
        try await rig.pass(16, until: "It is tried again") { await Self.isEnded(flow, in: rig) }
        await rig.stop()
    }

    /// A clearing can take minutes, and the pages are told once a minute whatever the store is at. The batch that the
    /// store had at the limit is not handed to it again.
    @Test func `it comes back at its limit while the store is busy, and what waits is written once after all`()
        async throws
    {
        let flow = MadeFlow(1, Self.app)
        let rig = try await Self.started(storing: [flow])
        let writes = await Self.writes(rig)
        await rig.sink.hold()
        rig.provider.send(.ended(flow.record(end: rig.clock.seconds)))
        try await rig.eventually("Its end is read") { rig.provider.isRead }
        let asleep = rig.clock.sleepers
        let writing = Task { await rig.pipeline.writeWhatWaits(atMost: .seconds(5)) }
        try await rig.eventually("The store has the batch") { await rig.sink.inside == 1 }
        try await rig.eventually("The limit is waited for") { !rig.clock.sleepers.subtracting(asleep).isEmpty }
        rig.clock.advance(by: .seconds(5))
        #expect(await result(of: writing)?.get() == false)
        #expect(await !Self.isEnded(flow, in: rig))
        await rig.sink.release()
        try await rig.eventually("It is written") { await Self.isEnded(flow, in: rig) }
        await Self.write(rig)
        #expect(await Self.writes(rig) == writes + 1)
        await rig.stop()
    }

    @Test func `before the start and after the end it does nothing`() async throws {
        let unstarted = PipelineRig(Self.app)
        await Self.write(unstarted)
        #expect(await unstarted.sink.model.steps.isEmpty)
        let rig = try await Self.started()
        await rig.stop()
        let steps = await rig.sink.model.steps.count
        await Self.write(rig)
        #expect(await rig.sink.model.steps.count == steps)
    }

    /// Pages read right after a call: once a minute in the app, and here every seven seconds, so that the calls fall
    /// anywhere between two regular commits. A connection ends in every second, and the read after it has its end. So
    /// what a page says is so was so at the last look before its read.
    @Test func `each call leaves nothing that was read of the provider for the next`() async throws {
        let flows = (1 ... 60).map { MadeFlow($0, Self.app) }
        let rig = try await Self.started(storing: flows)
        let start = rig.clock.seconds
        for (second, flow) in flows.enumerated() {
            rig.provider.send(.ended(flow.record(end: start + Double(second))))
            try await rig.eventually("Its end is read") { rig.provider.isRead }
            if second % 7 == 6 {
                await Self.write(rig)
                #expect(await rig.rows().values.count { !$0.isOpen } == second + 1)
            }
            rig.clock.advance(by: .seconds(1))
        }
        await rig.stop()
    }
}
