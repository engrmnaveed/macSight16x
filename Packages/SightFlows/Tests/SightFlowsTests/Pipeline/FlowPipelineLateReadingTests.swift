// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The pipeline over the real session service, when the signature of a session's root is read only after the root
/// started others. Before that, nothing says that they are in a session, or whose.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineLateReadingTests {
    /// The program is on the list of browsers by its signature, and the person said that it is an agent. Where a
    /// browser's session connects is never kept: not for a tool started after the reading, and not for one that was
    /// there before it and whose connection is stored already.
    @Test func `where the tools of a browser connect is not kept, also of those from before its signature was read`()
        async throws
    {
        let lines = ServiceLines(inside: 2, outside: 1, of: .webHelper, isAgentSigned: false)
        let session = try #require(lines.session)
        let (service, provider) = try await lines.service()
        let rig = PipelineRig(over: service)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }

        let early = lines.inside.enumerated().map { Self.flow($0.offset + 1, of: $0.element, at: 0) }
        let other = Self.flow(3, of: lines.outside[0], at: 0)
        (early + [other]).forEach { rig.provider.send(.appeared($0.record())) }
        try await rig.pass(16, until: "All are stored") { await rig.rows().count == 3 }
        for flow in early {
            let row = try #require(await rig.rows()[flow.id])
            #expect(row.attribution.session == nil)
            #expect(row.attribution.joinFlags.contains(.provisional), "it may still change")
            #expect(!row.facts.isFarEndNotKept)
        }

        var root = lines.signedAgent
        root.lastSeen = CoreBench.streamTime(rig.clock.seconds)
        let tool = lines.laterTool(at: rig.clock.seconds)
        provider.send([.changed(root), .appeared(tool)])
        try await rig.eventually("The service has worked it out") {
            guard case let .answered(answer) = await service.attribution(of: tool.key) else { return false }
            return answer.attribution.session == session
        }
        let late = Self.flow(4, of: tool.key, at: rig.clock.seconds)
        rig.provider.send(.appeared(late.record()))
        try await rig.pass(16, until: "The new one is stored, and the others are put right") {
            let rows = await rig.rows()
            return rows[late.id] != nil && early.allSatisfy { rows[$0.id]?.attribution.joinFlags == .revised }
        }

        let rows = await rig.rows()
        for flow in early + [late] {
            #expect(rows[flow.id]?.attribution.session == session)
            #expect(rows[flow.id]?.facts.isFarEndNotKept == true)
        }
        #expect(rows[other.id]?.attribution.session == nil)
        #expect(rows[other.id]?.facts.isFarEndNotKept == false)
        #expect(await rig.sink.model.refusals.isEmpty)

        await rig.stop()
        await service.stop()
    }

    private static func flow(_ number: Int, of process: ProcessKey, at seconds: Double) -> MadeFlow {
        var flow = MadeFlow(number, nil, at: seconds)
        flow.process = process
        return flow
    }
}
