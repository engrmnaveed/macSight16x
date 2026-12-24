// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import Testing

/// What the store is told of a quit, and when, and what a quit leaves to the next start (store.md §15.8). What the last
/// writes hold is in `FlowPipelineTests`. The limit is a ceiling for a test that hangs, not a time the tests are held
/// to.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineQuitTests {
    private static let app = MadeProcess.app(10)

    /// A rig whose pipeline reads its provider live.
    private static func started() async throws -> PipelineRig {
        let rig = PipelineRig(limits: FlowLimits(), app)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        return rig
    }

    /// A write that is under way waits for the store's own work on its files, which the quit has it give up.
    @Test func `the store is told before the pipeline waits for anything`() async throws {
        let rig = try await Self.started()
        await rig.sink.hold(untilQuit: true)
        rig.provider.send(.appeared(MadeFlow(1, Self.app).record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(31, until: "Its write is under way") { await rig.sink.inside == 1 }
        #expect(await rig.sink.toldOfQuit == nil)
        let quit = Task { await rig.pipeline.stop(rebuilding: false) }
        // Told any later, the quit would wait for the write and the write for the quit. This fails instead.
        try? await rig.eventually("The store is told of the quit") { await rig.sink.toldOfQuit != nil }
        await rig.sink.release()
        #expect(await result(of: quit) != nil)
        #expect(await rig.rows().count == 1)
    }

    /// Only one that keeps the record of a Sight that will not start again has the files rebuilt.
    @Test(arguments: [false, true])
    func `a quit rebuilds nothing and says what is owed, and only one that asks for it rebuilds`(
        rebuilding: Bool
    ) async throws {
        let rig = try await Self.started()
        await rig.sink.oweCompaction()
        #expect(await rig.stop(rebuilding: rebuilding) == (rebuilding ? .done : .owed))
        #expect(await rig.sink.compactions == (rebuilding ? 1 : 0))
        #expect(await rig.sink.toldOfQuit == rebuilding)
    }

    @Test func `an erase is no quit`() async throws {
        let rig = try await Self.started()
        let erasing = Task { try await rig.pipeline.erase { await rig.sink.erase() } }
        try await result(of: erasing)?.get()
        #expect(await rig.sink.toldOfQuit == nil)
        await rig.stop()
    }
}
