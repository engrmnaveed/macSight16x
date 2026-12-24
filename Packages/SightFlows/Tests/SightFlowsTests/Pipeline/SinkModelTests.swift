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
        var sink = SinkModel()
        _ = sink.take(.scrub(MadeProcess.browsers))
        let capabilities = ProviderCapabilities.sampling
        _ = try sink.take(.openRun(capabilities.provider, FlowRun(
            capabilities: capabilities, started: Fixture.time(0), streamOffset: 0, offsetSettled: true
        )))
        if let stored = handed.stored {
            _ = try sink.take(.write(FlowBatch(sessions: [Self.session(handed.kind, stored)])))
        }
        let facts = try Fixture.facts()
        let attribution = try Self.attribution(FlowRootProgram(handed.answered, of: handed.kind.root))
        // Without its far end it is taken whatever the session is.
        for (facts, isTaken) in [(facts, handed.isTaken), (facts.farEndNotKept(), true)] {
            var sink = sink
            _ = try sink.take(.write(FlowBatch(changes: [.opened(FlowOpening(
                run: FlowRunID(rawValue: 1), facts: facts, attribution: attribution, destination: facts.destination
            ))])))
            #expect(sink.refusals == (isTaken ? [] : [.sessionFarEnd]))
            #expect(sink.rows.count == (isTaken ? 1 : 0))
        }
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
