// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The pipeline over the real session service, as the app joins them: one service is both the feed of the sessions and
/// the source of the records behind an answer.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineOverServiceTests {
    /// Sixty processes connect at one moment, most of them an agent's, as when a build or a test run begins.
    private static let lines = ServiceLines(inside: 40, outside: 20)

    /// Every one of them is stored with its own program and with whose it is, by an answer that is final.
    ///
    /// With `isProviderBusy` the service waits all the while for the provider to come back from being told that a page
    /// is open: neither the answers nor the records wait for it.
    @Test(arguments: [false, true])
    func `sixty processes due at once are all stored with who made their connections`(isProviderBusy: Bool)
        async throws
    {
        let lines = Self.lines
        let session = try #require(lines.session)
        let (service, provider) = try await lines.service()
        let rig = PipelineRig(over: service)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        var watching: Task<Void, Never>?
        if isProviderBusy {
            provider.hold()
            watching = Task { await service.setWatched(true) }
            try await rig.eventually("The service waits for the provider") { provider.isHolding }
        }

        let processes = lines.inside + lines.outside
        #expect(processes.count == 60)
        let flows = processes.enumerated().map { number, process in
            var flow = MadeFlow(number + 1, nil)
            flow.process = process
            return flow
        }
        flows.forEach { rig.provider.send(.appeared($0.record())) }
        rig.provider.send(.lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "All are stored") { await rig.rows().count == flows.count }

        let rows = await rig.rows()
        for flow in flows {
            let made = try #require(rows[flow.id]?.attribution)
            let process = try #require(flow.process)
            let isInside = lines.inside.contains(process)
            #expect(made.process?.key == process)
            #expect(made.process?.path == .known(ObservedString(SeamProgram.tool.path)))
            #expect(made.session == (isInside ? session : nil))
            #expect(made.rootRunning == (isInside ? .known(true) : nil))
            #expect(made.joinFlags.isEmpty)
        }
        #expect(await rig.sink.model.refusals.isEmpty)
        #expect(provider.isHolding == isProviderBusy)

        provider.release()
        await watching?.value
        await rig.stop()
        await service.stop()
    }

    /// The records of the processes above say that a signature is still to come, which may make one of them an agent.
    /// So a connection is stored with an answer that may still change, and gets the final one once it is read. Which
    /// session that names is the seam's to say (docs/engineering/actors-and-agents.md §4).
    @Test func `an answer is final only once the signatures of the processes above are read`() async throws {
        let lines = ServiceLines(inside: 2, outside: 0, isAgentSigned: false)
        let (service, provider) = try await lines.service()
        let rig = PipelineRig(over: service)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }

        var flow = MadeFlow(1, nil)
        flow.process = lines.inside[1]
        rig.provider.send(.appeared(flow.record()))
        try await rig.pass(16, until: "It is stored") { await rig.rows()[flow.id] != nil }
        #expect(await rig.rows()[flow.id]?.attribution.joinFlags.contains(.provisional) == true)

        var agent = lines.signedAgent
        agent.lastSeen = CoreBench.streamTime(rig.clock.seconds)
        provider.send([.changed(agent)])
        // The service has a clock of its own, on which it waits for its stream to go quiet.
        try await rig.eventually("The service has worked it out") {
            guard case let .answered(answer) = await service.attribution(of: lines.agent) else { return false }
            return answer.attribution.session == lines.session
        }
        try await rig.pass(16, until: "It has the final answer") {
            await rig.rows()[flow.id]?.attribution.joinFlags == .revised
        }
        #expect(await rig.sink.model.refusals.isEmpty)

        await rig.stop()
        await service.stop()
    }
}
