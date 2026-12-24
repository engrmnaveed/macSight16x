// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
@testable import SightFlows
import SightNet
import Testing

/// What the model of the store refuses though the pipeline should never hand it over. A rule that no test ever saw
/// refuse anything would say nothing by its silence in the made-up worlds.
struct SinkModelTests {
    /// A connection of a session that is handed over with its far end.
    struct Handed: CustomTestStringConvertible {
        let kind: RootKind
        /// What its answer knows of the session's program.
        let answered: SessionRootProgram
        /// What the session's own row was stored with before, if it was.
        var stored: SessionRootProgram?
        let isTaken: Bool

        var testDescription: String {
            "\(kind.testDescription), \(isTaken ? "taken" : "refused")"
        }
    }

    private static let handed = RootKind.allCases.flatMap { kind in
        [
            Handed(kind: kind, answered: kind.program, isTaken: !kind.isBrowsers),
            Handed(kind: kind, answered: kind.unsigned, isTaken: false),
            Handed(kind: kind, answered: .notKnown, isTaken: false),
            // The row says it, and the answer that knows less takes nothing from it.
            Handed(kind: kind, answered: .notKnown, stored: kind.program, isTaken: !kind.isBrowsers),
        ]
    }

    @Test(arguments: handed)
    func `a far end is taken in a session only when it is known to be no browser's`(handed: Handed) throws {
        let sink = try Self.sink(handed.kind, stored: handed.stored)
        let facts = try Fixture.facts()
        let attribution = try Self.attribution(FlowRootProgram(handed.answered, of: handed.kind.root))
        // Without its far end it is taken whatever the session is.
        for (facts, isTaken) in [(facts, handed.isTaken), (facts.farEndNotKept(), true)] {
            var sink = sink
            _ = try sink.take(Self.opened(facts, attribution))
            #expect(sink.refusals == (isTaken ? [] : [.sessionFarEnd]))
            #expect(sink.rows.count == (isTaken ? 1 : 0))
        }
    }

    // MARK: - Cleared

    /// A connection of the example agent's session, whose row knows the whole program, that was taken with its far end
    /// on an answer that knows less.
    struct Taken: CustomTestStringConvertible {
        let testDescription: String
        let answered: SessionRootProgram
        /// The list it is cleared by.
        let list: BrowserList
        let isKept: Bool
    }

    /// A list that names the example agent's own signature.
    private static let longerList = BrowserList(bundlePaths: [], signatures: [BrowserSignature(
        teamIdentifier: "EXAMPLETEAM", signingIdentifier: "com.example.agent", programName: "another-name"
    )])

    private static let taken = [
        Taken(testDescription: "nothing, the same list", answered: .notKnown, list: MadeProcess.browsers, isKept: true),
        Taken(testDescription: "nothing, a longer list", answered: .notKnown, list: longerList, isKept: false),
        Taken(testDescription: "a signature that is not covered, a longer list", answered: SessionRootProgram(
            path: MadeSession.agentProgram.path, signing: .unknown(.notCovered)
        ), list: longerList, isKept: false),
    ]

    /// Only what is stored of the session is asked, as when the connection was written. By its answer the first would
    /// be cleared for nothing, and the last would stay though its session is a listed browser's.
    @Test(arguments: taken)
    func `a session is cleared by what is stored of its program`(taken: Taken) throws {
        var sink = try Self.sink(.agent, stored: MadeSession.agentProgram)
        let facts = try Fixture.facts()
        let attribution = try Self.attribution(FlowRootProgram(taken.answered, of: RootKind.agent.root))
        _ = try sink.take(Self.opened(facts, attribution))
        #expect(sink.rows[facts.connection]?.facts == facts)
        _ = sink.take(.scrub(taken.list))
        #expect(sink.rows[facts.connection]?.facts == (taken.isKept ? facts : facts.farEndNotKept()))
    }

    // MARK: - Making it

    /// A store with a run, and with a session's row if there is something to store of its program.
    private static func sink(_ kind: RootKind, stored: SessionRootProgram?) throws -> SinkModel {
        var sink = SinkModel()
        _ = sink.take(.scrub(MadeProcess.browsers))
        let capabilities = ProviderCapabilities.sampling
        _ = try sink.take(.openRun(capabilities.provider, FlowRun(
            capabilities: capabilities, started: Fixture.time(0), streamOffset: 0, offsetSettled: true
        )))
        if let stored {
            _ = try sink.take(.write(FlowBatch(sessions: [session(kind, stored)])))
        }
        return sink
    }

    private static func opened(_ facts: FlowFacts, _ attribution: FlowAttribution) throws -> FlowStep {
        try .write(FlowBatch(changes: [.opened(FlowOpening(
            run: FlowRunID(rawValue: 1), facts: facts, attribution: attribution, destination: facts.destination
        ))]))
    }

    private static func session(_ kind: RootKind, _ program: SessionRootProgram) throws -> FlowSession {
        try FlowSession(
            rootProgram: FlowRootProgram(program, of: kind.root),
            actor: FlowActor(of: .session(kind.root), sessionKind: .agent),
            outer: nil,
            isChainComplete: true,
            project: .absent,
            hostName: .absent,
            firstSeen: Fixture.time(0),
            firstSeenIsStart: false,
            end: nil
        )
    }

    private static func attribution(_ program: FlowRootProgram) throws -> FlowAttribution {
        try FlowAttribution(
            process: Fixture.process(),
            actor: FlowActor(of: .session(program.session), sessionKind: .agent),
            rootProgram: program,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [],
            tool: .namedByProcess
        )
    }
}
