// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What the model of the store refuses though the pipeline should never hand it over. A rule that no test ever saw
/// refuse anything would say nothing by its silence in the made-up worlds.
struct SinkModelTests {
    /// What becomes of a connection that is handed over with its far end.
    enum Outcome: String {
        case taken, refused
        /// The connection is taken without its far end.
        case leftOut = "left out"
    }

    /// A connection of a session that is handed over with its far end.
    struct Handed: CustomTestStringConvertible {
        let kind: RootKind
        /// What its answer knows of the session's program.
        let answered: SessionRootProgram
        /// What the session's own row was stored with before, if it was.
        var stored: SessionRootProgram?
        let outcome: Outcome

        var testDescription: String {
            "\(kind.testDescription), \(outcome.rawValue)"
        }
    }

    private static let handed = RootKind.allCases.flatMap { kind in
        let known: Outcome = kind.isBrowsers ? .refused : .taken
        return [
            Handed(kind: kind, answered: kind.program, outcome: known),
            Handed(kind: kind, answered: kind.unsigned, outcome: .refused),
            Handed(kind: kind, answered: .notKnown, outcome: .refused),
            // The row says it, and the answer that knows less takes nothing from it.
            Handed(kind: kind, answered: .notKnown, stored: kind.program, outcome: known),
        ]
    }

    /// The program of the example agent as another copy of it, and one that is only known to be there.
    private static let otherCopy = SessionRootProgram(
        path: .known(ObservedString("/opt/other/bin/example-agent")), signing: MadeSession.agentProgram.signing
    )
    private static let unsignedCopy = SessionRootProgram(path: otherCopy.path, signing: .unknown(.notReported))

    /// The row has one program and the answer names another: after Sight was off, the process may run another copy.
    /// The connection is taken and its far end is not, whichever of the two is a browser's.
    private static let ofTwoPrograms = [
        // Neither is one.
        Handed(kind: .toldOpener, answered: otherCopy, stored: MadeSession.agentProgram, outcome: .leftOut),
        // The answer names a browser, and the row does not.
        Handed(kind: .toldOpener, answered: MadeSession.openerProgram, stored: otherCopy, outcome: .leftOut),
        Handed(kind: .agent, answered: MadeSession.listedProgram, stored: otherCopy, outcome: .leftOut),
        // The row says a browser, and the answer names an honest program.
        Handed(kind: .toldOpener, answered: otherCopy, stored: MadeSession.openerProgram, outcome: .leftOut),
        Handed(kind: .agent, answered: otherCopy, stored: MadeSession.listedProgram, outcome: .leftOut),
        // The signature of one never lands beside the path of the other.
        Handed(kind: .toldOpener, answered: otherCopy, stored: RootKind.agent.unsigned, outcome: .leftOut),
        Handed(kind: .agent, answered: MadeSession.agentProgram, stored: unsignedCopy, outcome: .leftOut),
        // Of an agent of the registry only the signature is asked about, and that is the same.
        Handed(kind: .agent, answered: otherCopy, stored: MadeSession.agentProgram, outcome: .taken),
    ]

    /// An answer whose provider can never read a signature. By itself it is no browser's where the program's file is
    /// not called like a listed one, so whoever hands the far end over does right. The row can know better, from a run
    /// with another provider.
    private static func unread(_ program: SessionRootProgram) -> SessionRootProgram {
        SessionRootProgram(path: program.path, signing: .unknown(.notCovered))
    }

    private static let ofNoSignature = [
        Handed(kind: .agent, answered: unread(MadeSession.agentProgram), outcome: .taken),
        Handed(
            kind: .agent, answered: unread(MadeSession.agentProgram), stored: MadeSession.agentProgram, outcome: .taken
        ),
        Handed(
            kind: .agent, answered: unread(MadeSession.listedProgram), stored: MadeSession.listedProgram,
            outcome: .leftOut
        ),
        // One the person added, in an app that opens web links: the answer says so by itself.
        Handed(
            kind: .toldOpener, answered: unread(MadeSession.openerProgram), stored: MadeSession.openerProgram,
            outcome: .refused
        ),
    ]

    @Test(arguments: handed + ofTwoPrograms + ofNoSignature)
    func `a far end is taken in a session only when it is known to be no browser's`(handed: Handed) throws {
        let sink = try Self.sink(handed.kind, stored: handed.stored)
        let facts = try Fixture.facts()
        let attribution = try Self.attribution(FlowRootProgram(handed.answered, of: handed.kind.root))
        // Without its far end it is taken whatever the session is.
        for (facts, outcome) in [(facts, handed.outcome), (facts.farEndNotKept(), .taken)] {
            var sink = sink
            _ = try sink.take(Self.opened(facts, attribution))
            #expect(sink.refusals == (outcome == .refused ? [.sessionFarEnd] : []))
            #expect(sink.farEndsLeftOut == (outcome == .leftOut ? 1 : 0))
            let stored = switch outcome {
            case .taken: facts
            case .leftOut: facts.farEndNotKept()
            case .refused: FlowFacts?.none
            }
            #expect(sink.rows[facts.connection]?.facts == stored)
        }
    }

    // MARK: - An answer that may have lost a session

    /// It names no session, so no row of one can be asked, and the session may have been a browser's.
    @Test func `a far end is refused beside an answer that may have lost a session`() throws {
        let sink = try Self.sink(.agent, stored: nil)
        let facts = try Fixture.facts()
        let (sure, provisional) = try (Self.ofNoSession([]), Self.ofNoSession(.provisional))
        let inDoubt = try Self.ofNoSession(.mayHaveLostSession)
        let revised = try Self.ofNoSession([.mayHaveLostSession, .revised])

        // By its first record, and without its far end it is taken.
        for (facts, attribution, isRefused) in [
            (facts, sure, false), (facts, inDoubt, true), (facts.farEndNotKept(), inDoubt, false),
        ] {
            var sink = sink
            _ = try sink.take(Self.opened(facts, attribution))
            #expect(sink.refusals == (isRefused ? [.lostSessionFarEnd] : []))
            #expect(sink.rows[facts.connection]?.facts == (isRefused ? nil : facts))
        }
        // By a revision, which takes the far end back or is refused.
        for keepsFarEnd in [false, true] {
            var sink = sink
            _ = try sink.take(Self.opened(facts, provisional))
            _ = try sink.take(.write(FlowBatch(changes: [.revised(FlowRevision(
                connection: facts.connection, attribution: revised, keepsFarEnd: keepsFarEnd
            ))])))
            #expect(sink.refusals == (keepsFarEnd ? [.lostSessionFarEnd] : []))
            #expect(sink.rows[facts.connection]?.facts == (keepsFarEnd ? facts : facts.farEndNotKept()))
        }
    }

    private static func ofNoSession(_ joinFlags: JoinFlags) throws -> FlowAttribution {
        let made = try Fixture.programAttribution()
        return try FlowAttribution(
            process: made.process,
            actor: made.actor,
            rootProgram: nil,
            strength: made.strength,
            chainComplete: made.chainComplete,
            rootRunning: made.rootRunning,
            joinFlags: joinFlags,
            tool: made.tool
        )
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
