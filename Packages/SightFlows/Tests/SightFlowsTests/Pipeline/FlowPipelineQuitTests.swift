// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import Testing

/// What the store is told of a quit, and when (store.md §15.8). What the last writes hold is in `FlowPipelineTests`.
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineQuitTests {
    /// A write that is under way waits for the store's own work on its files, which the quit has it give up.
    @Test func `the store is told before the pipeline waits for anything`() async throws {
        let app = MadeProcess.app(10)
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        await rig.sink.hold(untilQuit: true)
        rig.provider.send(.appeared(MadeFlow(1, app).record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(31, until: "Its write is under way") { await rig.sink.inside == 1 }
        #expect(await !rig.sink.isToldOfQuit)
        let quit = Task { await rig.pipeline.stop() }
        // Told any later, the quit would wait for the write and the write for the quit. This fails instead.
        try? await rig.eventually("The store is told of the quit") { await rig.sink.isToldOfQuit }
        await rig.sink.release()
        #expect(await result(of: quit) != nil)
        #expect(await rig.rows().count == 1)
    }

    @Test func `an erase is no quit`() async throws {
        let app = MadeProcess.app(10)
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        let erasing = Task { try await rig.pipeline.erase { await rig.sink.erase() } }
        try await result(of: erasing)?.get()
        #expect(await !rig.sink.isToldOfQuit)
        await rig.stop()
    }
}
