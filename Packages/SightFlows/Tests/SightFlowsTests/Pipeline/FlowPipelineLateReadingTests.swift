// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The pipeline over the real session service, when the signature of a session's root is read only after the root
/// started others. Before that, nothing says that they are in a session, or whose.
///
/// The root here is on the list of browsers by its signature, and the person said that it is an agent. Where a
/// browser's session connects is never kept: not for a tool started after the reading, and not for one that was there
/// before it and whose connection is stored already.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineLateReadingTests {
    @Test func `where the tools of a browser connect is not kept, also of those from before its signature was read`()
        async throws
    {
        let browser = try await UnreadBrowser()
        let rig = browser.rig
        let early = browser.lines.inside.enumerated().map { browser.connect($0.offset + 1, from: $0.element) }
        let other = browser.connect(3, from: browser.lines.outside[0])
        try await rig.pass(16, until: "All are stored") { await rig.rows().count == 3 }
        for flow in early {
            try await browser.expectOpen(flow)
        }

        let tool = browser.lines.tool(0, under: browser.lines.agent, at: rig.clock.seconds)
        browser.provider.send([.appeared(tool)])
        try await browser.read(workingOut: tool.key)
        let late = browser.connect(4, from: tool.key)
        try await rig.pass(16, until: "The new one is stored, and the others are put right") {
            let rows = await rig.rows()
            return rows[late.id] != nil && early.allSatisfy { rows[$0.id]?.attribution.joinFlags == .revised }
        }

        let rows = await rig.rows()
        for flow in early + [late] {
            #expect(rows[flow.id]?.attribution.session == browser.session)
            #expect(rows[flow.id]?.facts.isFarEndNotKept == true)
        }
        #expect(rows[other.id]?.attribution.session == nil)
        #expect(rows[other.id]?.facts.isFarEndNotKept == false)
        await browser.stop()
    }

    /// The records stop short of the browser: at the most links that are followed, or at a parent that the table let go
    /// of. Every one of them is read, and only the answer says that it may still change.
    @Test(arguments: [true, false])
    func `a tool that the records lead nowhere near its browser from is put right too`(isFarBelow: Bool) async throws {
        let browser = try await UnreadBrowser()
        let rig = browser.rig
        let tool = isFarBelow ? browser.startFarBelow() : try await browser.startBelowOneLetGo()
        try await browser.answered(tool)
        let records = await browser.service.records(along: tool)
        #expect(records.count == (isFarBelow ? 33 : 1))
        #expect(records.allSatisfy { $0.signing.isKnown })
        let flow = browser.connect(1, from: tool)
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        try await browser.expectOpen(flow)

        try await browser.read(workingOut: tool)
        try await rig.pass(16, until: "It is put right") {
            await rig.rows()[flow.id]?.attribution.joinFlags == .revised
        }

        #expect(await rig.rows()[flow.id]?.attribution.session == browser.session)
        #expect(await rig.rows()[flow.id]?.facts.isFarEndNotKept == true)
        await browser.stop()
    }
}

/// A browser that the person said is an agent, with two tools and its signature still to be read, over a real session
/// service with a pipeline that reads it.
private struct UnreadBrowser {
    let lines = ServiceLines(inside: 2, outside: 1, of: .webHelper, isAgentSigned: false)
    let session: SessionRoot
    let service: SessionService<ToldRecognizer>
    let provider: ServiceProcesses
    let rig: PipelineRig

    init() async throws {
        session = try #require(lines.session)
        (service, provider) = try await lines.service()
        let rig = PipelineRig(over: service)
        self.rig = rig
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
    }

    /// Reports a connection that a process opens now.
    func connect(_ number: Int, from process: ProcessKey) -> MadeFlow {
        var flow = MadeFlow(number, nil, at: rig.clock.seconds)
        flow.process = process
        rig.provider.send(.appeared(flow.record()))
        return flow
    }

    /// Starts forty tools, each under the one before and the first under one of the browser's. Gives the last.
    func startFarBelow() -> ProcessKey {
        var parent = lines.inside[0]
        for number in 0 ..< 40 {
            let tool = lines.tool(number, under: parent, at: 0)
            provider.send([.appeared(tool)])
            parent = tool.key
        }
        return parent
    }

    /// Starts a tool under one of the browser's that then exits, and has more exit after that than the table keeps.
    func startBelowOneLetGo() async throws -> ProcessKey {
        let tool = lines.tool(0, under: lines.inside[0], at: 0)
        provider.send([.appeared(tool)])
        // Asked about once the other is gone, it could not be told from a tool of nobody's.
        try await answered(tool.key)
        let above = lines.records.filter { $0.key == lines.inside[0] }
        let others = (1 ... SessionEngineLimits().exitedLimit).map { lines.tool($0, under: lines.shell, at: 0) }
        for var gone in above + others {
            if gone.key != lines.inside[0] {
                provider.send([.appeared(gone)])
            }
            gone.exit = ProcessExit(time: gone.lastSeen, isExact: false)
            provider.send([.exited(gone)])
        }
        try await rig.eventually("The one above it is let go of") {
            await service.records(along: tool.key).count == 1
        }
        return tool.key
    }

    /// Waits until the service has an answer for a process.
    func answered(_ process: ProcessKey) async throws {
        try await rig.eventually("The service has an answer for it") {
            guard case .answered = await service.attribution(of: process) else { return false }
            return true
        }
    }

    /// Reads the browser's signature, and waits until a process below it is worked out for that.
    func read(workingOut process: ProcessKey) async throws {
        var root = lines.signedAgent
        root.lastSeen = CoreBench.streamTime(rig.clock.seconds)
        provider.send([.changed(root)])
        // The service has a clock of its own, on which it waits for its stream to go quiet.
        try await rig.eventually("The service has worked it out") {
            guard case let .answered(answer) = await service.attribution(of: process) else { return false }
            return answer.attribution.session == session
        }
    }

    /// Expects a connection to be stored in no session, with where it goes and an answer that may still change.
    func expectOpen(_ flow: MadeFlow) async throws {
        let row = try #require(await rig.rows()[flow.id])
        #expect(row.attribution.session == nil)
        #expect(row.attribution.joinFlags.contains(.provisional))
        #expect(!row.facts.isFarEndNotKept)
    }

    func stop() async {
        #expect(await rig.sink.model.refusals.isEmpty)
        await rig.stop()
        await service.stop()
    }
}
