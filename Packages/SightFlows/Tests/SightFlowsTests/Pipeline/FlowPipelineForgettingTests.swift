// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// "Delete everything" over the real session service: the store's erase and then the session engine's, as the work of
/// one `FlowPipeline.erase(by:)`, so that nothing is asked of the engine in between and nothing it held is stored
/// again.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineForgettingTests {
    /// An agent with a tool that made a connection and one that has exited, and a tool of nobody's.
    private static let lines = ServiceLines(inside: 2, outside: 1)

    @Test func `after an erase a running session is found again as new, and nothing from before is told`()
        async throws
    {
        let lines = Self.lines
        let root = try #require(lines.session)
        let provider = ServiceProcesses()
        let sessions = try await Self.sessions(provider)
        let service = sessions.service
        provider.send(lines.opening)
        await service.waitUntilTaken(lines.opening.count)
        let rig = PipelineRig(over: service)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }

        try await Self.endTheLaterTool(provider, service, rig)
        let before = connect(1, from: lines.inside[0], in: rig)
        try await rig.pass(16, until: "It is stored") { await rig.rows()[before.id] != nil }
        #expect(await rig.rows()[before.id]?.attribution.session == root)

        rig.provider.setOpen([before.record(lastSeen: rig.clock.seconds)])
        let erasing = Task {
            try await rig.pipeline.erase {
                await rig.sink.erase()
                await sessions.forgetEverything()
                #expect(await service.snapshot().sessions.isEmpty)
            }
        }
        try await result(of: erasing)?.get()
        try #require(await service.attribution(of: lines.agent) == .notYetSeen)

        try await rig.eventually("Both are read again") {
            await rig.isLive() && rig.provider.subscriptions == 2 && provider.subscriptions == 2
        }
        let later = rig.clock.seconds
        provider.send(Self.openingAgain(at: later))
        try await rig.eventually("The session is found") { await !service.snapshot().sessions.isEmpty }
        let after = connect(2, from: lines.inside[0], in: rig)
        try await rig.pass(16, until: "The new one is stored") { await rig.rows()[after.id] != nil }

        let snapshot = await service.snapshot()
        let session = try #require(snapshot.sessions.first)
        #expect(snapshot.sessions.map(\.root) == [root])
        #expect(!session.firstSeenIsStart && session.firstSeen == CoreBench.streamTime(later))
        #expect(session.counts.joined == 1 && session.counts.membersRunning == 1 && session.gaps.latest == nil)
        #expect(snapshot.counts == SessionCounts())

        let model = await rig.sink.model
        #expect(Set(model.rows.keys) == [after.id])
        #expect(model.rows[after.id]?.attribution.session == root)
        #expect(Set(model.sessions.keys) == [root])
        #expect(model.gaps.isEmpty && model.exits.isEmpty && model.refusals.isEmpty)
        await rig.stop()
        await service.stop()
    }

    private static func sessions(_ provider: ServiceProcesses) async throws -> AnsweredSessions {
        let home = try #require(ProjectRule(home: "/Users/example"))
        return try await AnsweredSessions.start(
            registry: SeamList.pair(isSecond: false).checkedMatcher, answers: NoAnswers()
        ) { recognizer in
            await SessionService.start(
                provider: provider, recognizer: recognizer, began: CoreBench.streamTime(-1000), home: home
            )
        }
    }

    /// The later tool exits, so that the session has something to count.
    private static func endTheLaterTool(
        _ provider: ServiceProcesses, _ service: SessionService<ToldRecognizer>, _ rig: PipelineRig
    ) async throws {
        var gone = try #require(lines.records.first { $0.key == lines.inside[1] })
        gone.exit = ProcessExit(time: gone.lastSeen, isExact: false)
        provider.send([.exited(gone)])
        try await rig.eventually("The service has counted it") {
            await service.snapshot().sessions.first?.counts.membersRunning == 1
        }
        #expect(await service.snapshot().sessions.first?.counts.joined == 2)
    }

    /// The opening a new subscriber is given then: everything but the tool that exited, as last seen at that moment.
    private static func openingAgain(at seconds: Double) -> [ProcessEvent] {
        lines.records.filter { $0.key != lines.inside[1] }.map { record in
            var record = record
            record.lastSeen = CoreBench.streamTime(seconds)
            return .appeared(record)
        } + [.resynchronized]
    }

    private func connect(_ number: Int, from process: ProcessKey, in rig: PipelineRig) -> MadeFlow {
        var flow = MadeFlow(number, nil, at: rig.clock.seconds)
        flow.process = process
        rig.provider.send(.appeared(flow.record()))
        return flow
    }
}

/// The answers of a person who said nothing.
private struct NoAnswers: PersonsAnswers {
    func answers() async throws(AnswerRefusal) -> [ProgramSignature: PersonsAnswer] {
        [:]
    }

    func keep(_: PersonsAnswer, for _: ProgramSignature) async throws(AnswerRefusal) {}

    func takeBack(_: ProgramSignature) async throws(AnswerRefusal) {}
}
